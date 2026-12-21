#!/bin/sh
# test-staffdb.sh - tests of the staff store and its writers in scratch folders: bad input, backup,
# migration (idempotent, on a fixture copy) and two writers at once. POSIX sh.
# Exit codes: 0 all pass, 1 a test failed, 2 usage error.
set -eu

case ${1:-} in
	'') ;;
	-h | --help) echo "Usage: test-staffdb.sh   Run the tests of the staff store. Exit 0 pass, 1 fail, 2 usage error."; exit 0 ;;
	*) echo "test-staffdb.sh: takes no argument" >&2; exit 2 ;;
esac

HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
TODO=$HERE/todo.sh
STAFF=$HERE/staffdb.py
BACKUP=$HERE/backup.sh
MIGRATE=$HERE/migrate-to-db.py
LAUNCH=$HERE/../../aide-core-skill-usage/scripts/launch-check.sh
t=$(mktemp -d)
trap 'rm -rf "$t"' EXIT
export AIDE_DELIVERABLES_DIR="$t/d" AIDE_STATE_DIR="$t/state" AIDE_TODO_NO_PAGE=1
mkdir -p "$t/d/staff-todo.d"
printf '# Staff todo\n\n## In order\n\n' > "$t/d/staff-todo.d/staff-todo.md"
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

# ---- todo.sh: bad input (exit 2 usage, 1 refused) ----
expect "todo help" 0 'todo.sh' sh "$TODO" --help
expect "todo no command" 2 'no command' sh "$TODO"
expect "todo unknown command" 2 'unknown command' sh "$TODO" frob
expect "todo assign without agent" 2 'assign needs' sh "$TODO" assign "$T"
expect "todo bad task id" 2 'bad task' sh "$TODO" assign 'bad task' aide-manager
expect "todo bad agent" 2 'bad agent' sh "$TODO" assign "$T" 'bad/agent'
expect "todo load without file" 2 'load needs' sh "$TODO" load "$T"
expect "todo load missing file" 1 'no such file' sh "$TODO" load "$T" --file "$t/none.txt"
expect "todo report without note" 2 'needs --note' sh "$TODO" report "$T" 1.1
expect "todo report long note" 1 'limit is 80' sh "$TODO" report "$T" 1.1 --note "$(printf 'x%.0s' $(seq 1 81))"
expect "todo report with no task" 1 'no such task' sh "$TODO" report "$T" 1.1 --note x
expect "todo reject without why" 2 'reject needs' sh "$TODO" reject "$T" 1.1
expect "todo status two tasks" 2 'at most' sh "$TODO" status a b
expect "todo ack without id" 2 'ack needs' sh "$TODO" ack
expect "todo bad list" 2 'bad list' sh "$TODO" --list 'Bad!' status
expect "todo add empty" 2 'empty text' sh "$TODO" add ' '

# ---- a normal run: assign, load, report, gate, ok, reject ----
expect "todo add item" 0 'added' sh "$TODO" add "Test item"
expect "todo assign" 0 'assigned' sh "$TODO" assign "$T" aide-manager
expect "todo assign other agent refused" 1 'belongs to' sh "$TODO" assign "$T" aide-other
expect "todo load" 0 '1.2 Restate' sh "$TODO" load "$T" --file "$t/wf.txt"
expect "todo report 1.2 before 1.1" 1 'next step is 1.1' sh "$TODO" report "$T" 1.2 --note x
expect "todo report 1.1" 0 'continue' sh "$TODO" report "$T" 1.1 --note asked
expect "todo report gate 1.2" 0 'wait for ok' sh "$TODO" report "$T" 1.2 --note restated
expect "todo report while waiting" 1 'needs the assistant' sh "$TODO" report "$T" 1.3 --note x
expect "todo ok 1.2" 0 'ok ' sh "$TODO" ok "$T" 1.2
expect "todo ok a step not waiting" 1 'not waiting' sh "$TODO" ok "$T" 1.3
expect "todo status shows done" 0 '\[x\] 1.2 Restate' sh "$TODO" status "$T"
expect "todo assign again, same agent" 0 'assigned' sh "$TODO" assign "$T" aide-manager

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

# ---- backup: bad folder, keeps the last 10, never inside git ----
expect "backup takes no argument" 2 'takes no argument' sh "$BACKUP" extra
b=$t/backups
expect "backup copies the store" 0 'staff-' env AIDE_BACKUP_DIR="$b" sh "$BACKUP"
i=0
while [ "$i" -lt 12 ]; do AIDE_BACKUP_DIR="$b" sh "$BACKUP" >/dev/null; i=$((i + 1)); done
n=$(find "$b" -name 'staff-*.db' | wc -l | tr -d ' ')
if [ "$n" = 10 ]; then echo "ok   backup keeps 10"; else echo "FAIL backup kept $n"; bad=1; fi
copy=$(find "$b" -name 'staff-*.db' | head -n 1)
if [ "$(python3 -I -c 'import sqlite3,sys; print(sqlite3.connect(sys.argv[1]).execute("PRAGMA integrity_check").fetchone()[0])' "$copy")" = ok ]; then echo "ok   backup is a valid store"
else echo "FAIL backup integrity"; bad=1; fi
mkdir -p "$t/repo" && git -C "$t/repo" init -q 2>/dev/null
expect "backup refuses a git folder" 1 'git repository' env AIDE_BACKUP_DIR="$t/repo/b" sh "$BACKUP"
expect "backup with no store" 1 'no store' env AIDE_STATE_DIR="$t/empty" sh "$BACKUP"

# ---- migration: fixture copy, counts, idempotent ----
m=$t/mig
mkdir -p "$m/d/staff-todo.d/tasks/$T" "$m/d/aide-manager/2026-12-19-change-old.d"
printf 'aide-manager\n' > "$m/d/staff-todo.d/tasks/$T/agent"
printf '1.1\tInterview\n1.2\tRestate\n' > "$m/d/staff-todo.d/tasks/$T/steps"
printf '1.1\tok\tInterview\tev.md\tasked\n' > "$m/d/staff-todo.d/tasks/$T/state"
printf '1.2\n' > "$m/d/staff-todo.d/tasks/$T/gates"
printf '1.1\t2020-01-01T00:00:00Z\tno\tev.md\n' > "$m/d/aide-manager/2026-12-19-change-old.d/workflow.tsv"
expect "migrate bad args" 2 'usage' python3 -I "$MIGRATE"
out1=$(AIDE_STATE_DIR="$m/state" python3 -I "$MIGRATE" "$m/d")
if printf '%s\n' "$out1" | grep -q 'todo tasks: imported 1, skipped 0, steps 2' && printf '%s\n' "$out1" | grep -q 'workflows: imported 1, skipped 0, steps 1'; then echo "ok   migrate first run counts"
else echo "FAIL migrate first run: $out1"; bad=1; fi
expect "migrate second run imports nothing" 0 'todo tasks: imported 0, skipped 1' env AIDE_STATE_DIR="$m/state" python3 -I "$MIGRATE" "$m/d"
steps=$(python3 -I -c 'import sqlite3,sys; print(sqlite3.connect(sys.argv[1]).execute("SELECT COUNT(*) FROM step").fetchone()[0])' "$m/state/staff.db")
if [ "$steps" = 3 ]; then echo "ok   migrate keeps 3 steps after two runs"; else echo "FAIL migrate steps $steps"; bad=1; fi
if [ -f "$m/d/staff-todo.d/tasks/$T/steps" ] && [ -f "$m/d/aide-manager/2026-12-19-change-old.d/workflow.tsv" ]; then echo "ok   migrate keeps the old files"
else echo "FAIL migrate removed a file"; bad=1; fi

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
expect "launch with a matching ALLOW passes" 0 "launch $T 1.3: google/gemini-3.8-flash" sh "$TODO" launch "$T" 1.3 --model google/gemini-3.8-flash --gate "$GATE_OK"
if [ "$(count_rows "SELECT COUNT(*) FROM history WHERE event = 'launch' AND text = '$GATE_OK'")" = 1 ]; then echo "ok   launch writes a history row"
else echo "FAIL launch history row missing"; bad=1; fi
expect "launch with an ASK line refuses" 1 'says ASK' sh "$TODO" launch "$T" 1.3 --model google/gemini-3.8-flash --gate "ASK gemini google/gemini-3.8-flash: 20 of 20 daily launches used today"
expect "launch with a mismatched model refuses" 1 'not google/gemini-3.8-flash-lite' sh "$TODO" launch "$T" 1.3 --model google/gemini-3.8-flash-lite --gate "$GATE_OK"
if [ "$(count_rows "SELECT COUNT(*) FROM history WHERE event = 'launch'")" = 1 ]; then echo "ok   refused launches write no history"
else echo "FAIL refused launch wrote history"; bad=1; fi

# ---- the list: one-time import, then the file is written from list_item ----
l=$t/list
mkdir -p "$l/d/staff-todo.d"
cat > "$l/d/staff-todo.d/staff-todo.md" <<'LIST'
<!-- kind: default -->
# Test to-do

Updated 2026-01-01.

## In order

- [x] 1 First item

    - [x] 1.1 Step one
    - [ ] 1.2 Step two

- [ ] 2 ▶ Second item

## Other

- [ ] A1 Third item

    - Task 2026-01-01-x, aide-manager
        - [ ] 1 Hidden step
LIST
# shellcheck disable=SC2317 # lst is called through expect
lst() { env AIDE_DELIVERABLES_DIR="$l/d" AIDE_STATE_DIR="$l/state" sh "$TODO" "$@"; }
expect "list import counts" 0 'rows 5, task-block lines 1' lst import-list
n=$(python3 -I -c 'import sqlite3,sys; print(sqlite3.connect(sys.argv[1]).execute("SELECT COUNT(*) FROM list_item").fetchone()[0])' "$l/state/staff.db")
if [ "$n" = 5 ]; then echo "ok   list import stores 5 rows"; else echo "FAIL list rows $n"; bad=1; fi
if grep -q '^Updated 2026-01-01' "$l/d/staff-todo.d/staff-todo.md" && grep -q '^## Other' "$l/d/staff-todo.d/staff-todo.md"; then echo "ok   list file is written from the store"
else echo "FAIL list file after import"; bad=1; fi
expect "list shows the focus mark" 0 '2 ▶ Second item' lst list
expect "list done 2" 0 '\[x\] 2 ▶ Second item' lst "done" 2
if grep -q '^- \[x\] 2 ▶ Second item' "$l/d/staff-todo.d/staff-todo.md"; then echo "ok   done is written to the file"
else echo "FAIL done not in the file"; bad=1; fi
expect "list add 3" 0 'added 3' lst add "Fourth item"
expect "list remove 3" 0 'removed 3' lst remove 3 --why "test"
expect "list add after remove keeps the id" 0 'added 4' lst add "Fifth item"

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
