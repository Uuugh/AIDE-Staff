#!/bin/sh
# Test for count-requests.sh. Builds a fixture database in a temp folder and checks the counts.
# Usage: count-requests-test.sh
# Exit: 0 all checks passed, 1 a check failed, 2 usage error.
set -eu

dir=$(cd "$(dirname "$0")" && pwd)
counter=$dir/count-requests.sh
fails=0
tmp=$(mktemp -d "${TMPDIR:-/tmp}/count-requests.XXXXXX")
trap 'rm -rf "$tmp"' EXIT INT TERM

[ $# -eq 0 ] || { printf 'usage: count-requests-test.sh\n' >&2; exit 2; }

db=$tmp/opencode.db

# Fixture: two models, two Pacific dates, a user row, a row with no model id.
# Times are chosen so the UTC date and the Pacific date differ for some rows.
python3 -I -c '
import json, sqlite3, sys
from datetime import datetime
from zoneinfo import ZoneInfo
PT = ZoneInfo("America/Los_Angeles")
conn = sqlite3.connect(sys.argv[1])
conn.execute("CREATE TABLE session_message (id TEXT PRIMARY KEY, session_id TEXT, type TEXT, seq INTEGER, time_created INTEGER, time_updated INTEGER, data TEXT)")
rows = [
    # (type, local time in Pacific, data)
    ("assistant", "2026-12-21 10:00", {"model": {"id": "claude-haiku-5-5", "providerID": "anthropic"}}),
    ("assistant", "2026-12-21 23:30", {"model": {"id": "claude-haiku-5-5", "providerID": "anthropic"}}),  # 2026-12-22 UTC
    ("assistant", "2026-12-20 16:30", {"model": {"id": "claude-haiku-5-5", "providerID": "anthropic"}}),  # 2026-12-21 UTC
    ("assistant", "2026-12-21 09:00", {"model": {"id": "other-model-1", "providerID": "other"}}),
    ("assistant", "2026-12-21 12:00", {"tokens": 5}),
    ("user", "2026-12-21 11:00", {"model": {"id": "claude-haiku-5-5", "providerID": "anthropic"}}),
    ("assistant", "2026-12-20 08:00", {"model": {"id": "other-model-1", "providerID": "other"}}),
]
for i, (typ, local, data) in enumerate(rows):
    ms = int(datetime.strptime(local, "%Y-%m-%d %H:%M").replace(tzinfo=PT).timestamp() * 1000)
    conn.execute("INSERT INTO session_message VALUES (?, ?, ?, ?, ?, ?, ?)",
                 ("m%d" % i, "s1", typ, i, ms, ms, json.dumps(data)))
conn.commit()
conn.close()
' "$db"

check() {  # check NAME EXPECTED ACTUAL
  if [ "$2" = "$3" ]; then
    printf 'ok   %s\n' "$1"
  else
    printf 'FAIL %s\n--- expected\n%s\n--- actual\n%s\n' "$1" "$2" "$3" >&2
    fails=$((fails + 1))
  fi
}

out=$(sh "$counter" --db "$db" --date 2026-12-21)
check "date 2026-12-21, all models" "(unknown) 1
claude-haiku-5-5 2
other-model-1 1" "$out"
out=$(sh "$counter" --db "$db" --date=2026-12-20)
check "date 2026-12-20 (--date= form)" "claude-haiku-5-5 1
other-model-1 1" "$out"
out=$(sh "$counter" --db "$db" --date 2026-12-21 --model haiku)
check "model filter haiku" "claude-haiku-5-5 2" "$out"
out=$(sh "$counter" --db "$db" --date 2026-12-22)
check "empty day prints nothing" "" "$out"

# Exit codes: usage errors must return 2; a missing database must return 1.
for args in "--date 2026-13-01" "--date 21-12-2026" "--date" "--bogus" "extra" "--model"; do
  rc=0
  # shellcheck disable=SC2086
  sh "$counter" --db "$db" $args >/dev/null 2>&1 || rc=$?
  check "usage error: $args" "2" "$rc"
done
rc=0; sh "$counter" --db "$tmp/missing.db" --date 2026-12-21 >/dev/null 2>&1 || rc=$?
check "missing database exits 1" "1" "$rc"
rc=0; sh "$counter" --help >/dev/null 2>&1 || rc=$?
check "--help exits 0" "0" "$rc"

if [ "$fails" -eq 0 ]; then
  printf 'all checks passed\n'
  exit 0
fi
printf '%d check(s) failed\n' "$fails" >&2
exit 1
