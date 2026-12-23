#!/bin/sh
# verify-db.sh - test a merged DB in a throwaway `opencode serve`, away from the live service.
# Shell: POSIX sh. Needs: opencode, python3, mktemp, cp, kill. Never touches the live DB or config.
set -eu

usage() {
  cat <<'EOT'
Usage: verify-db.sh MERGED_DB [--port N] [--prompt]
Copies MERGED_DB into new XDG_CONFIG_HOME, XDG_DATA_HOME and XDG_STATE_HOME folders, starts
`opencode serve` on 127.0.0.1:PORT (default 4299) with a throwaway password, prints the
session count and the number of messages of the newest session, then stops it.
--prompt also sends one test prompt with `opencode run` (uses the logins in the copy).
Exit: 0 all checks passed, 1 a check failed, 2 usage error.
EOT
}
case ${1:-} in -h|--help) usage; exit 0 ;; '') usage >&2; exit 2 ;; esac
db=$1; shift; port=4299; prompt=0
while [ $# -gt 0 ]; do
  case $1 in
    --port) port=${2:?port}; shift 2 ;;
    --prompt) prompt=1; shift ;;
    *) usage >&2; exit 2 ;;
  esac
done
[ -f "$db" ] || { printf 'verify-db.sh: no such file: %s\n' "$db" >&2; exit 1; }
tmp=$(mktemp -d)
pid=''
cleanup() { [ -z "$pid" ] || kill "$pid" 2>/dev/null || true; rm -rf -- "$tmp"; }
trap cleanup EXIT
mkdir -p "$tmp/c" "$tmp/d/opencode" "$tmp/s"
cp -- "$db" "$tmp/d/opencode/opencode.db"; chmod 600 "$tmp/d/opencode/opencode.db"
export XDG_CONFIG_HOME="$tmp/c" XDG_DATA_HOME="$tmp/d" XDG_STATE_HOME="$tmp/s" OPENCODE_PASSWORD="verify-$$"
# copy the live config, so that the sandbox knows the same providers
[ ! -d "$HOME/.config/opencode" ] || cp -a "$HOME/.config/opencode" "$tmp/c/" 2>/dev/null || true
rm -f "$tmp/c/opencode/service.json"
opencode serve --hostname 127.0.0.1 --port "$port" >"$tmp/serve.log" 2>&1 &
pid=$!
base=http://127.0.0.1:$port
n=''
for _ in $(seq 1 30); do
  n=$(python3 -I "$(dirname -- "$0")/sessions.py" count --base "$base" 2>/dev/null) && break
  n=''; sleep 1
done
[ -n "$n" ] || { printf 'FAIL: the sandbox service did not answer. Log tail:\n'; tail -5 "$tmp/serve.log"; exit 1; }
printf 'sandbox sessions: %s\n' "$n"
python3 -I - "$base" <<'PY' || exit 1
import base64, json, os, sys, urllib.request
base = sys.argv[1]
h = {"Authorization": "Basic " + base64.b64encode(("opencode:" + os.environ["OPENCODE_PASSWORD"]).encode()).decode()}
def get(p):
    return json.load(urllib.request.urlopen(urllib.request.Request(base + p, headers=h), timeout=60))
s = get("/api/session?limit=1")["data"]
if not s:
    sys.exit("FAIL: no sessions")
m = get("/api/session/%s/message?limit=200" % s[0]["id"])["data"]
print("newest session %s: %d messages readable (first page)" % (s[0]["id"], len(m)))
sys.exit(0 if m else 1)
PY
if [ "$prompt" = 1 ]; then
  if timeout 180 opencode run --title verify-db "Reply with the single word: ok" >"$tmp/run.log" 2>&1; then
    printf 'test prompt: ok\n'
  else
    printf 'FAIL: test prompt. Log tail:\n'; tail -5 "$tmp/run.log"; exit 1
  fi
fi
printf 'PASS\n'
