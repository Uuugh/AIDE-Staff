#!/usr/bin/env python3
"""Read-only parser: one JSON line per OpenCode session (one run = one session).

Usage:  python3 -I parse-sessions.py [path/to/opencode.db]

Reads only session_v2 and session_message. The database is opened with
mode=ro and nothing is written. Sessions with no assistant messages are skipped.
Message text, titles and the credential table are never read or printed.

Output fields per line:
  session_id, started, ended      ISO 8601 UTC (from session_v2 time columns)
  model, model_provider           session model id; falls back to the newest
                                  assistant message's model when the session has none
  tokens_in, tokens_out           session_v2 token totals (null if NULL in the row)
  message_count                   all session_message rows for the session
  assistant_count                 assistant rows for the session
"""
import json
import os
import sqlite3
import sys
from datetime import datetime, timezone
from urllib.parse import quote

DEFAULT_DB = os.path.join(os.path.expanduser("~"), ".local", "share", "opencode", "opencode.db")

SESSION_SQL = """
SELECT s.id, s.model, s.tokens_input, s.tokens_output, s.time_created, s.time_updated,
       (SELECT COUNT(*) FROM session_message m WHERE m.session_id = s.id) AS message_count,
       (SELECT COUNT(*) FROM session_message m
         WHERE m.session_id = s.id AND m.type = 'assistant') AS assistant_count
FROM session_v2 s
ORDER BY s.time_created, s.id
"""

LAST_ASSISTANT_SQL = """
SELECT data FROM session_message
WHERE session_id = ? AND type = 'assistant'
ORDER BY time_created DESC, seq DESC
LIMIT 1
"""


def iso(ms):
    if ms is None:
        return None
    return datetime.fromtimestamp(ms / 1000, tz=timezone.utc).isoformat().replace("+00:00", "Z")


def model_from_json(text):
    """Return (id, providerID) from a JSON model object, or (None, None)."""
    try:
        obj = json.loads(text) if isinstance(text, str) else None
    except ValueError:
        return None, None
    if not isinstance(obj, dict):
        return None, None
    return obj.get("id"), obj.get("providerID")


def main(argv):
    db = argv[1] if len(argv) > 1 else DEFAULT_DB
    uri = "file:" + quote(os.path.abspath(db)) + "?mode=ro"
    try:
        conn = sqlite3.connect(uri, uri=True)
    except sqlite3.Error as exc:
        print("cannot open database read-only: %s" % exc, file=sys.stderr)
        return 1

    try:
        rows = conn.execute(SESSION_SQL).fetchall()
        for (sid, model_text, tin, tout, created, updated,
             msg_count, asst_count) in rows:
            if not asst_count:
                continue
            model, provider = model_from_json(model_text)
            if model is None:
                last = conn.execute(LAST_ASSISTANT_SQL, (sid,)).fetchone()
                if last is not None:
                    try:
                        data = json.loads(last[0])
                        m = data.get("model") if isinstance(data, dict) else None
                        if isinstance(m, dict):
                            model, provider = m.get("id"), m.get("providerID")
                    except (ValueError, TypeError):
                        pass
            record = {
                "session_id": sid,
                "started": iso(created),
                "ended": iso(updated),
                "model": model,
                "model_provider": provider,
                "tokens_in": tin,
                "tokens_out": tout,
                "message_count": msg_count,
                "assistant_count": asst_count,
            }
            sys.stdout.write(json.dumps(record) + "\n")
    except sqlite3.Error as exc:
        print("query failed: %s" % exc, file=sys.stderr)
        return 1
    finally:
        conn.close()
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
