#!/bin/sh
# test-staffdb.sh - tests of the old staff store (staffdb.py) in scratch folders: bad input, history,
# usage, launch, sources and two writers at once. POSIX sh. todo.sh is retired (Job 140).
# Exit codes: 0 all pass, 1 a test failed, 2 usage error.
set -eu

case ${1:-} in
	'') ;;
	-h | --help) echo "Usage: test-staffdb.sh   Run the tests of the staff store. Exit 0 pass, 1 fail, 2 usage error."; exit 0 ;;
	*) echo "test-staffdb.sh: takes no argument" >&2; exit 2 ;;
esac

HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
STAFF=$HERE/staffdb.py
LAUNCH=$HERE/../../aide-core-skill-usage/scripts/launch-check.sh
t=$(mktemp -d)
trap 'rm -rf "$t"' EXIT
export AIDE_DELIVERABLES_DIR="$t/d" AIDE_STATE_DIR="$t/state"
bad=0

# expect LABEL RC PATTERN CMD...: run a command; check its exit code and a pattern in its output.
expect() {
	label=$1 want=$2 pat=$3
	shift 3
	rc=0
	out=$("$@" 2>&1) || rc=$?
	if [ "$rc" = "$want" ] && printf '%s\n' "$out" | grep -q -- "$pat"; then echo "ok   $label"
	else echo "FAIL $label (rc=$rc, wanted $want and '$pat'): $out"; bad=1; fi
}

# count_rows SQL: one number from the store, read with python.
count_rows() { python3 -I -c 'import sqlite3,sys; print(sqlite3.connect(sys.argv[1]).execute(sys.argv[2]).fetchone()[0])' "$t/state/staff.db" "$1"; }

T=2026-12-19-change-test
printf '1.1 Interview\n1.2 Restate [gate]\n1.3 Build\n' > "$t/wf.txt"

# ---- staffdb.py: a task with a workflow, one report and one decision (writes the history) ----
expect "staffdb assign" 0 '' python3 -I "$STAFF" assign "$T" aide-manager ''
expect "staffdb assign other agent refused" 1 'belongs to' python3 -I "$STAFF" assign "$T" aide-other ''
expect "staffdb load" 0 '1.2 Restate' python3 -I "$STAFF" load "$T" "$t/wf.txt"
expect "staffdb report 1.2 before 1.1" 1 'next step is 1.1' python3 -I "$STAFF" report "$T" 1.2 x ''
expect "staffdb report 1.1" 0 'continue' python3 -I "$STAFF" report "$T" 1.1 asked ''
expect "staffdb report gate 1.2" 0 'wait for ok' python3 -I "$STAFF" report "$T" 1.2 restated ''
expect "staffdb decide 1.2" 0 'ok ' python3 -I "$STAFF" decide "$T" 1.2 ok ''
expect "staffdb decide a step not waiting" 1 'not waiting' python3 -I "$STAFF" decide "$T" 1.3 ok ''

# ---- staffdb.py: bad input ----
expect "staffdb no command" 2 'usage' python3 -I "$STAFF"
expect "staffdb unknown command" 2 'usage' python3 -I "$STAFF" frob
expect "staffdb decide bad verdict" 2 'usage' python3 -I "$STAFF" decide "$T" 1.1 maybe x
expect "staffdb status missing task" 1 'no such task' python3 -I "$STAFF" status nope
expect "staffdb wf-has missing" 1 '' python3 -I "$STAFF" wf-has nope
expect "staffdb wf-add without workflow" 1 'no workflow' python3 -I "$STAFF" wf-add nope 1.1 no x
expect "staffdb agent of missing task" 1 '' python3 -I "$STAFF" agent nope

# ---- history is append only ----
hist=$(count_rows 'SELECT COUNT(*) FROM history')
rc=0; python3 -I -c 'import sqlite3,sys; c=sqlite3.connect(sys.argv[1]); c.execute("DELETE FROM history")' "$t/state/staff.db" 2>/dev/null || rc=$?
if [ "$rc" != 0 ] && [ "$(count_rows 'SELECT COUNT(*) FROM history')" = "$hist" ]; then echo "ok   history refuses delete"
else echo "FAIL history delete was allowed"; bad=1; fi

# ---- foreign keys are on: a step of a task that does not exist is refused ----
rc=0; python3 -I -c 'import sqlite3,sys; c=sqlite3.connect(sys.argv[1]); c.execute("PRAGMA foreign_keys=ON"); c.execute("INSERT INTO step (task_id, kind, path, pos) VALUES (?, ?, ?, ?)", ("ghost", "todo", "1", 1))' "$t/state/staff.db" 2>/dev/null || rc=$?
if [ "$rc" != 0 ]; then echo "ok   foreign key refuses an orphan step"
else echo "FAIL orphan step was accepted"; bad=1; fi

# ---- backup: the store copy is valid and the last 10 are kept ----
b=$t/backups
i=0
while [ "$i" -lt 12 ]; do python3 -I "$STAFF" backup "$b" >/dev/null; i=$((i + 1)); done
n=$(find "$b" -name 'staff-*.db' | wc -l | tr -d ' ')
if [ "$n" = 10 ]; then echo "ok   backup keeps 10"; else echo "FAIL backup kept $n"; bad=1; fi
copy=$(find "$b" -name 'staff-*.db' | head -n 1)
if [ "$(python3 -I -c 'import sqlite3,sys; print(sqlite3.connect(sys.argv[1]).execute("PRAGMA integrity_check").fetchone()[0])' "$copy")" = ok ]; then echo "ok   backup is a valid store"
else echo "FAIL backup integrity"; bad=1; fi

# ---- two writers at once: each write waits for the other (one writer at a time) ----
i=0
(while [ "$i" -lt 40 ]; do python3 -I "$STAFF" assign "a-$i" aide-manager '' || exit 1; i=$((i + 1)); done) &
p1=$!
j=0
(while [ "$j" -lt 40 ]; do python3 -I "$STAFF" assign "b-$j" aide-manager '' || exit 1; j=$((j + 1)); done) &
p2=$!
rc1=0; rc2=0
wait "$p1" || rc1=$?
wait "$p2" || rc2=$?
tasks=$(count_rows "SELECT COUNT(*) FROM task WHERE id LIKE 'a-%' OR id LIKE 'b-%'")
if [ "$rc1" = 0 ] && [ "$rc2" = 0 ] && [ "$tasks" = 80 ]; then echo "ok   two writers: 80 tasks, no error"
else echo "FAIL two writers (rc $rc1 $rc2, tasks $tasks)"; bad=1; fi

# ---- usage: a reading, a run start, a run end (cost and estimate), an estimate ----
expect "usage reading before" 0 '^1$' python3 -I "$STAFF" reading-add anthropic five_hour 60 2026-12-20T17:40:00Z test
expect "usage reading after" 0 '^2$' python3 -I "$STAFF" reading-add anthropic five_hour 50 2026-12-20T17:40:00Z test
expect "usage reading bad pct" 1 'from 0 to 100' python3 -I "$STAFF" reading-add anthropic five_hour 150 '' test
expect "usage reading bad args" 2 'usage' python3 -I "$STAFF" reading-add anthropic five_hour
expect "usage run start" 0 '^1$' python3 -I "$STAFF" run-start usage-test claude-test build M 1
expect "usage run start, missing reading" 1 'no usage reading' python3 -I "$STAFF" run-start usage-test claude-test build M 99
expect "usage run end with cost" 0 'run 1 cost_pct=10.00' python3 -I "$STAFF" run-end 1 2
expect "usage run end writes the estimate" 0 'estimate build M claude-test: n=1 mean_pct=10.00 low_conf=yes' python3 -I "$STAFF" estimate build M claude-test
expect "usage run end twice refused" 1 'already ended' python3 -I "$STAFF" run-end 1 2
expect "usage estimate of no runs" 0 'n=0 mean_pct=none low_conf=yes' python3 -I "$STAFF" estimate build S claude-test
expect "usage estimate bad args" 2 'usage' python3 -I "$STAFF" estimate build M
if [ "$(count_rows 'SELECT COUNT(*) FROM usage_estimate')" = 2 ]; then echo "ok   usage estimate rows stored"
else echo "FAIL usage estimate rows"; bad=1; fi

# ---- launch: the gate line must allow the launch and name the model; a refusal writes nothing ----
GATE_OK="ALLOW gemini google/gemini-3.8-flash: 0 of 20 daily launches used today"
expect "launch with a matching ALLOW passes" 0 "launch $T 1.3: google/gemini-3.8-flash" python3 -I "$STAFF" launch "$T" 1.3 google/gemini-3.8-flash "$GATE_OK"
if [ "$(count_rows "SELECT COUNT(*) FROM history WHERE event = 'launch' AND text = '$GATE_OK'")" = 1 ]; then echo "ok   launch writes a history row"
else echo "FAIL launch history row missing"; bad=1; fi
expect "launch with an ASK line refuses" 1 'says ASK' python3 -I "$STAFF" launch "$T" 1.3 google/gemini-3.8-flash "ASK gemini google/gemini-3.8-flash: 20 of 20 daily launches used today"
expect "launch with a mismatched model refuses" 1 'not google/gemini-3.8-flash-lite' python3 -I "$STAFF" launch "$T" 1.3 google/gemini-3.8-flash-lite "$GATE_OK"
if [ "$(count_rows "SELECT COUNT(*) FROM history WHERE event = 'launch'")" = 1 ]; then echo "ok   refused launches write no history"
else echo "FAIL refused launch wrote history"; bad=1; fi

# ---- usage sources: the table, its seed rows, and the gate's dispatch (launch-check.sh) ----
expect "source list seeds four rows" 0 '^gemini.local.count.1' python3 -I "$STAFF" source-list
expect "source list has anthropic quota" 0 '^anthropic.quota.execute.1' python3 -I "$STAFF" source-list
expect "source list has copilot disabled" 0 '^copilot.openusage..0' python3 -I "$STAFF" source-list
expect "source list has openai disabled" 0 '^openai.openusage..0' python3 -I "$STAFF" source-list
if [ "$(count_rows 'SELECT COUNT(*) FROM usage_source')" = 4 ]; then echo "ok   seed inserts exactly 4 rows"
else echo "FAIL seed row count"; bad=1; fi
expect "source set known provider" 0 'source anthropic openusage enabled=0' python3 -I "$STAFF" source-set anthropic openusage 'openusage usage' 0 "test note"
expect "source set unknown provider accepted" 0 'source mystery quota enabled=0' python3 -I "$STAFF" source-set mystery quota '' 0 "not seeded"
expect "source set bad tool refused" 1 'TOOL must be' python3 -I "$STAFF" source-set anthropic frob x 1 n
expect "source set bad enabled is usage" 2 'usage' python3 -I "$STAFF" source-set anthropic quota x 2 n
expect "source set tab in note refused" 1 'tabs' python3 -I "$STAFF" source-set anthropic quota x 1 "$(printf 'a\tb')"
expect "source list shows the update" 0 '^anthropic.openusage.openusage usage.0.test note' python3 -I "$STAFF" source-list
if [ "$(count_rows "SELECT COUNT(*) FROM history WHERE event = 'source-set'")" = 2 ]; then echo "ok   source set writes history rows"
else echo "FAIL source history rows"; bad=1; fi

# Dispatch: the table row makes the gate run openusage; hub, cookies and update are refused (exit 2) before any run.
python3 -I "$STAFF" source-set anthropic openusage "openusage usage --hub" 1 "test" > /dev/null
expect "dispatch refuses hub" 2 'names hub' env AIDE_STATE_DIR="$t/state" sh "$LAUNCH" claude 90 90
python3 -I "$STAFF" source-set anthropic openusage "openusage usage --cookies" 1 "test" > /dev/null
expect "dispatch refuses cookies" 2 'names cookies' env AIDE_STATE_DIR="$t/state" sh "$LAUNCH" claude 90 90
python3 -I "$STAFF" source-set anthropic openusage "openusage update" 1 "test" > /dev/null
expect "dispatch refuses update check" 2 'update check' env AIDE_STATE_DIR="$t/state" sh "$LAUNCH" claude 90 90
python3 -I "$STAFF" source-set anthropic openusage "openusage usage;rm" 1 "test" > /dev/null
expect "dispatch refuses shell characters" 2 'may hold only' env AIDE_STATE_DIR="$t/state" sh "$LAUNCH" claude 90 90
python3 -I "$STAFF" source-set anthropic openusage "openusage usage --hub" 0 "test" > /dev/null
expect "dispatch skips a disabled row" 0 'ALLOW claude: used' env AIDE_STATE_DIR="$t/state" sh "$LAUNCH" claude 90 90
python3 -I "$STAFF" source-set anthropic openusage "openusage usage" 1 "test" > /dev/null
if command -v openusage > /dev/null 2>&1; then echo "skip dispatch fallback (openusage is installed here)"
else
  expect "dispatch falls back when openusage is missing" 0 'openusage is not on PATH' env AIDE_STATE_DIR="$t/state" sh "$LAUNCH" claude 90 90
  expect "fallback keeps the verdict line" 0 'ALLOW claude: used 10% (5h) 10% (week)' env AIDE_STATE_DIR="$t/state" sh "$LAUNCH" claude 90 90
fi
python3 -I "$STAFF" source-set anthropic quota execute 1 "restored" > /dev/null

[ "$bad" = 0 ] && echo "all staff store tests pass"
exit "$bad"
