#!/usr/bin/env python3
"""Move OpenCode sessions through the HTTP API of a RUNNING service. Only adds, never deletes.
Usage:
  sessions.py import DIR [--base URL]    DIR holds ses_*.json {info, messages, location}
  sessions.py export DIR [--base URL]    write ses_*.json from a service (for example a sandbox
                                         serving a copy of an old DB). Writes only into DIR.
  sessions.py count [--base URL]         print the number of sessions
  sessions.py delete ID [--base URL]     delete ONE session (a parent deletes its children): back up first
Default base: port from service.json (127.0.0.1). Password: $OPENCODE_PASSWORD, else service.json.
import: parents first; 409 = exists; PARTIAL = exists with fewer messages than the file (back up,
delete it, import again). Repairs old exports (see fix()). Never prints the password."""
import base64, glob, json, os, sys, urllib.error, urllib.request

args = sys.argv[1:]
base = ""
if "--base" in args:
    i = args.index("--base"); base = args[i + 1].rstrip("/"); del args[i:i + 2]
if not args or args[0] not in ("import", "export", "count", "delete"):
    sys.exit(__doc__)
cmd = args[0]
pw = os.environ.get("OPENCODE_PASSWORD", "")
for f in ("~/.config/opencode/service.json", "~/.local/state/opencode/service.json"):
    p = os.path.expanduser(f)
    if os.path.exists(p):
        try:
            svc = json.load(open(p))
        except (ValueError, OSError):
            continue
        pw = pw or svc.get("password", "")
        if not base and svc.get("port"):
            base = "http://127.0.0.1:%s" % svc["port"]
base = base or "http://127.0.0.1:4096"
auth = "Basic " + base64.b64encode(("opencode:" + pw).encode()).decode()


def call(method, path, body=None):
    req = urllib.request.Request(base + path, method=method,
                                 headers={"Authorization": auth, "Content-Type": "application/json"},
                                 data=json.dumps(body).encode() if body is not None else None)
    try:
        with urllib.request.urlopen(req, timeout=120) as r:
            return r.status, r.read()
    except urllib.error.HTTPError as e:
        return e.code, e.read()
    except OSError as e:
        sys.exit("cannot reach %s: %s" % (base, e))


def jget(path):
    code, body = call("GET", path)
    if code != 200:
        sys.exit("GET %s -> %s" % (path, code))
    return json.loads(body)


def fix(ex):
    """Old exports: parts must be text/reasoning/tool; tool parts need id/name/state.content (non-empty);
    assistant needs agent, model, finish (enum) and rawFinish (string); all need time.created."""
    enum = ("stop", "length", "tool-calls", "content-filter", "error", "other", "unknown")
    for m in ex.get("messages", []):
        t = (m.get("time") or {}).get("created", 0)
        m.setdefault("time", {}).setdefault("created", t)
        if m.get("type") == "assistant":
            m.setdefault("agent", "build")
            m.setdefault("model", {"id": "unknown", "providerID": "unknown"})
            if m.get("finish") not in enum:
                m["finish"] = "stop"
            m["rawFinish"] = str(m.get("rawFinish") or m["finish"])
        key = "parts" if "parts" in m else "content"
        if not isinstance(m.get(key), list):
            continue
        keep = []
        for p in m[key]:
            if p.get("type") not in ("text", "reasoning", "tool"):
                continue
            p.setdefault("time", {}).setdefault("created", t)
            if p["type"] == "tool":
                p.setdefault("id", p.get("callID", "call"))
                p.setdefault("name", p.get("tool", "tool"))
                st = p.setdefault("state", {})
                if not st.get("content"):  # must hold at least one item (tested on v2.5)
                    txt = (st.get("error") or {}).get("message") or st.get("output") or ""
                    st["content"] = [{"type": "text", "text": str(txt)}]
            keep.append(p)
        m[key] = keep
    return ex


def paged(path):
    """All items of a list endpoint. The API allows limit<=200 and returns newest first."""
    out, cur = [], ""
    while True:
        # the cursor already holds the order; sending both is a 400
        d = jget(path.split("&order=")[0] + "&cursor=" + cur if cur else path)
        out += d["data"]
        cur = (d.get("cursor") or {}).get("next")
        if not cur or not d["data"]:
            return out


def list_sessions():
    return paged("/api/session?limit=200")


def messages(sid):
    return paged("/api/session/%s/message?limit=200&order=asc" % sid)


if cmd == "count":
    print(len(list_sessions()))
elif cmd == "delete":
    code, _ = call("DELETE", "/api/session/%s" % args[1])
    print("deleted" if code in (200, 204) else "FAILED %s" % code)
elif cmd == "export":
    os.makedirs(args[1], exist_ok=True)
    n = 0
    for s in list_sessions():
        msgs = messages(s["id"])
        json.dump({"info": s, "messages": msgs, "location": s.get("location")},
                  open(os.path.join(args[1], s["id"] + ".json"), "w"))
        n += 1
    print("exported", n)
else:
    items = [json.load(open(f)) for f in sorted(glob.glob(os.path.join(args[1], "ses_*.json")))]
    by_id = {i["info"]["id"]: i for i in items}
    order, seen = [], set()

    def visit(i):
        pid = i["info"].get("parentID")
        if pid in by_id and pid not in seen:
            visit(by_id[pid])
        if i["info"]["id"] not in seen:
            seen.add(i["info"]["id"]); order.append(i)
    for i in items:
        visit(i)
    res = {"imported": 0, "skipped": 0, "partial": 0, "failed": 0}
    for i in order:
        sid = i["info"]["id"]
        i.setdefault("location", i["info"].get("location"))
        code, _ = call("POST", "/api/experimental/session/import", fix(i))
        if code == 409:
            have = len(messages(sid))
            if 0 <= have < len(i.get("messages", [])):
                res["partial"] += 1; print("PARTIAL", sid, have, "<", len(i["messages"]))
            else:
                res["skipped"] += 1
        elif code in (200, 201):
            res["imported"] += 1
        else:
            res["failed"] += 1; print("FAILED", sid, code, _[:200].decode("utf-8", "replace"))
    print(res)
    sys.exit(1 if res["failed"] else 0)
