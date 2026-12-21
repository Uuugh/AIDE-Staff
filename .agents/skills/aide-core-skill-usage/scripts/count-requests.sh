#!/bin/sh
# Count assistant requests per model for one Pacific day, from the OpenCode database.
# Read only: the database is opened with mode=ro. Message text and credentials are never read or printed.
#
# Usage: count-requests.sh [--date YYYY-MM-DD] [--model SUBSTRING] [--db PATH]
#   --date   Pacific day to count (default: today in America/Los_Angeles)
#   --model  only models whose id contains SUBSTRING (case-sensitive)
#   --by-provider  name each line PROVIDER/MODEL
#   --db     database file (default: ~/.local/share/opencode/opencode.db)
# Output: one line per model, "MODEL COUNT", sorted by model id. Models with no requests are not printed.
# Exit: 0 ok, 1 runtime failure (database missing or unreadable), 2 usage error.
#
# The model id is read the same way as parse-sessions.py: data.model.id of assistant rows.
# Rows with no model id are counted as "(unknown)".

usage() {
  printf 'usage: count-requests.sh [--date YYYY-MM-DD] [--model SUBSTRING] [--db PATH]\n' >&2
  printf 'try: count-requests.sh --help\n' >&2
  exit 2
}

usage_error() {
  printf 'count-requests.sh: %s\n' "$1" >&2
  usage
}

die() {
  printf 'count-requests.sh: %s\n' "$1" >&2
  exit 1
}

help() {
  cat <<'EOF'
count-requests.sh: count assistant requests per model for one Pacific day.

Usage: count-requests.sh [--date YYYY-MM-DD] [--model SUBSTRING] [--db PATH]

  --date YYYY-MM-DD   Pacific day to count (default: today in America/Los_Angeles)
  --model SUBSTRING   only models whose id contains SUBSTRING (case-sensitive)
  --by-provider       name each line PROVIDER/MODEL
  --db PATH           database file (default: ~/.local/share/opencode/opencode.db)
  -h, --help          show this help

Output: one line per model, "MODEL COUNT". Read only; no message text is printed.
Exit: 0 ok, 1 runtime failure, 2 usage error.
EOF
  exit 0
}

# The Python reads the database with sqlite3 in read-only URI mode, converts each
# assistant row's time_created (UTC milliseconds) to a Pacific date, and counts by model.
# Arguments: db, date (empty = today in Pacific time), model substring (empty = all).
py_count() {
  python3 -I -c '
import json
import os
import sqlite3
import sys
from collections import Counter
from datetime import date, datetime, timezone
from urllib.parse import quote
from zoneinfo import ZoneInfo

PT = ZoneInfo("America/Los_Angeles")
db, day, sub = sys.argv[1], sys.argv[2], sys.argv[3]

if day:
    try:
        target = date.fromisoformat(day)
    except ValueError:
        print("count-requests.sh: not a valid date: %s" % day, file=sys.stderr)
        sys.exit(2)
else:
    target = datetime.now(PT).date()

uri = "file:" + quote(os.path.abspath(db)) + "?mode=ro"
try:
    conn = sqlite3.connect(uri, uri=True)
except sqlite3.Error as exc:
    print("count-requests.sh: cannot open database read-only: %s" % exc, file=sys.stderr)
    sys.exit(1)

counts = Counter()
import os
by_provider = os.environ.get("AIDE_BY_PROVIDER") == "1"
try:
    cur = conn.execute("SELECT data, time_created FROM session_message WHERE type = ?", ("assistant",))
    for text, created in cur:
        if created is None:
            continue
        pacific_day = datetime.fromtimestamp(created / 1000, tz=timezone.utc).astimezone(PT).date()
        model = None
        try:
            obj = json.loads(text) if isinstance(text, str) else None
            m = obj.get("model") if isinstance(obj, dict) else None
            if isinstance(m, dict):
                model = m.get("id")
                if by_provider and isinstance(model, str) and isinstance(m.get("providerID"), str):
                    model = m["providerID"] + "/" + model
        except ValueError:
            model = None
        if not isinstance(model, str) or not model:
            model = "(unknown)"
        if pacific_day == target and (not sub or sub in model):
            counts[model] += 1
except sqlite3.Error as exc:
    print("count-requests.sh: query failed: %s" % exc, file=sys.stderr)
    sys.exit(1)
finally:
    conn.close()

for model in sorted(counts):
    print("%s %d" % (model, counts[model]))
' "$1" "$2" "$3"
}

main() {
  day=
  model=
  unset AIDE_BY_PROVIDER
  db=
  while [ $# -gt 0 ]; do
    case $1 in
      -h|--help)
        help ;;
      --date)
        [ $# -ge 2 ] || usage_error "--date needs a value"
        day=$2; shift 2 ;;
      --date=*)
        day=${1#--date=}; shift ;;
      --by-provider)
        AIDE_BY_PROVIDER=1; export AIDE_BY_PROVIDER; shift ;;
      --model)
        [ $# -ge 2 ] || usage_error "--model needs a value"
        model=$2; shift 2 ;;
      --model=*)
        model=${1#--model=}; shift ;;
      --db)
        [ $# -ge 2 ] || usage_error "--db needs a value"
        db=$2; shift 2 ;;
      --db=*)
        db=${1#--db=}; shift ;;
      --)
        shift
        [ $# -eq 0 ] || usage_error "unexpected argument: $1"
        ;;
      -*)
        usage_error "unknown option: $1" ;;
      *)
        usage_error "unexpected argument: $1" ;;
    esac
  done

  if [ -n "$day" ]; then
    case $day in
      [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]) ;;
      *) usage_error "--date must be YYYY-MM-DD" ;;
    esac
  fi

  if [ -z "$db" ]; then
    [ -n "${HOME:-}" ] || die "HOME is not set; use --db"
    db=$HOME/.local/share/opencode/opencode.db
  fi
  [ -f "$db" ] || die "database not found: $db"
  command -v python3 >/dev/null 2>&1 || die "python3 is required"

  rc=0
  py_count "$db" "$day" "$model" || rc=$?
  exit "$rc"
}

main "$@"
