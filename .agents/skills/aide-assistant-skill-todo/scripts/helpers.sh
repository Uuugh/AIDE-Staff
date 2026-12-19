#!/bin/sh
# helpers.sh - list the running helper sessions (subagents) and flag a stall.
# Shell: POSIX sh. Needs: python3. Reads the OpenCode database read-only; never writes.
# Why here: this skill tracks helper tasks; the stall check belongs with them.
# One line per helper: id agent state idle_minutes STALL|ok
# Env: OPENCODE_DB (default ~/.local/share/opencode/opencode.db), HELPER_STALL_MIN (default 10).
set -eu

usage() {
  cat <<'EOF2'
Usage:
  helpers.sh            list running helpers: ID AGENT STATE IDLE_MIN STALL|ok
  helpers.sh --all      also list helpers that are idle (not running)
  helpers.sh --help
STALL: running with no message for HELPER_STALL_MIN minutes (default 10).
Exit: 0 ok, 1 runtime failure, 2 usage error.
EOF2
}

all=0
case "${1:-}" in
  '') ;;
  --all) all=1 ;;
  -h|--help) usage; exit 0 ;;
  *) printf 'helpers.sh: unknown argument: %s\n' "$1" >&2; usage >&2; exit 2 ;;
esac
[ $# -le 1 ] || { printf 'helpers.sh: too many arguments\n' >&2; usage >&2; exit 2; }

db=${OPENCODE_DB:-$HOME/.local/share/opencode/opencode.db}
stall=${HELPER_STALL_MIN:-10}
case $stall in ''|*[!0-9]*) printf 'helpers.sh: HELPER_STALL_MIN must be a whole number\n' >&2; exit 2 ;; esac
[ -f "$db" ] || { printf 'helpers.sh: no database at %s\n' "$db" >&2; exit 1; }
command -v python3 >/dev/null 2>&1 || { printf 'helpers.sh: python3 is needed\n' >&2; exit 1; }

python3 -I - "$db" "$stall" "$all" <<'PY'
import sqlite3, sys, time
db, stall, show_all = sys.argv[1], int(sys.argv[2]), sys.argv[3] == "1"
try:
    c = sqlite3.connect("file:" + db + "?mode=ro", uri=True)
    rows = c.execute("""
      select s.id, coalesce(s.agent,'-'), s.time_busy, s.time_idle, s.time_updated,
             (select max(m.time_created) from session_message m where m.session_id = s.id)
      from session_v2 s
      where s.parent_id is not null and s.time_archived is null
      order by s.time_updated desc""").fetchall()
except sqlite3.Error as e:
    print("helpers.sh: database error: %s" % e, file=sys.stderr)
    sys.exit(1)
now = int(time.time() * 1000)
for sid, agent, busy, idle, upd, msg in rows:
    running = busy is not None and (idle is None or busy > idle)
    if not running and not show_all:
        continue
    last = max(x for x in (upd, msg, busy) if x is not None)
    mins = max(0, (now - last) // 60000)
    state = "running" if running else "idle"
    flag = "STALL" if running and mins >= stall else "ok"
    print("%s %s %s %dmin %s" % (sid, agent, state, mins, flag))
PY
