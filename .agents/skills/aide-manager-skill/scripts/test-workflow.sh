#!/bin/sh
# test-workflow.sh - tests of workflow.sh in a scratch deliverables folder, with bad input. POSIX sh.
# Exit codes: 0 all pass, 1 a test failed, 2 usage error.
set -eu

case ${1:-} in
  '') ;;
  -h | --help) echo "Usage: test-workflow.sh   Run the tests of workflow.sh. Exit 0 pass, 1 fail, 2 usage error."; exit 0 ;;
  *) echo "test-workflow.sh: takes no argument" >&2; exit 2 ;;
esac

HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
LIB=$HERE/../../aide-core-skill-librarian/scripts/librarian.sh
t=$(mktemp -d)
trap 'rm -rf "$t"' EXIT
AIDE_DELIVERABLES_DIR=$t/d
export AIDE_DELIVERABLES_DIR
# The store is a scratch file too; the page is not rebuilt in tests.
AIDE_STATE_DIR=$t/state
export AIDE_STATE_DIR
AIDE_TODO_NO_PAGE=1
export AIDE_TODO_NO_PAGE
STAFF=$HERE/../../aide-assistant-skill-todo/scripts/staffdb.py
mkdir -p "$t/d"
bad=0

# expect LABEL RC PATTERN ARGS...: run workflow.sh; check exit code and a pattern in the output.
expect() {
  label=$1 want=$2 pat=$3
  shift 3
  rc=0
  out=$(sh "$HERE/workflow.sh" "$@" 2>&1) || rc=$?
  if [ "$rc" = "$want" ] && printf '%s\n' "$out" | grep -q -- "$pat"; then echo "ok   $label"
  else echo "FAIL $label (rc=$rc, wanted $want and '$pat'): $out"; bad=1; fi
}

count() { find "$t/d/aide-manager" -maxdepth 1 -name '*.d' 2>/dev/null | wc -l | tr -d ' '; }

expect "help" 0 'workflow.sh new TOPIC' --help
expect "no command" 2 'command must be' ''
expect "unknown command" 2 'command must be' frob x
expect "unknown option" 2 'unknown option' --zap
expect "bad topic" 2 'bad topic' new Bad_Topic
expect "new without topic" 2 'needs one TOPIC' new
expect "done without step" 2 'needs TOPIC and STEP' 'done' foo
expect "run without command" 2 'needs TOPIC and -- COMMAND' run
expect "status of a missing topic" 1 'no workflow' status nothing-here

# new: one folder, verb kept once
expect "new makes a task" 0 'created .*-create-alpha.d' new alpha
[ "$(count)" = 1 ] || { echo "FAIL new made $(count) folders"; bad=1; }
expect "new again is refused" 1 'open workflow exists' new alpha
expect "new with the verb in the topic" 0 'created .*-change-beta.d' new change-beta
case $(ls "$t/d/aide-manager") in *create-change*) echo "FAIL doubled verb"; bad=1 ;; *) echo "ok   no doubled verb" ;; esac
sh "$LIB" new aide-manager fix gamma >/dev/null
before=$(count)
expect "new keeps a librarian folder" 0 'created .*-fix-gamma.d' new fix-gamma
[ "$(count)" = "$before" ] || { echo "FAIL new made a second folder"; bad=1; }
expect "new refuses a full id with no folder" 1 'no task folder' new 2020-01-01-create-nope

# next, done and its refusals
id=''
for f in "$t/d/aide-manager"/*-create-alpha.d; do id=${f##*/}; id=${id%.d}; done
expect "next shows step 1.1" 0 'step 1.1: Interview' next "$id"
expect "done needs evidence" 1 'evidence is missing' 'done' "$id" 1.1
expect "done refuses a later step" 1 'current step is 1.1' 'done' "$id" 1.2
expect "unknown step" 2 'unknown step' 'done' "$id" 9.9
echo "Q and A" > "$t/d/aide-manager/$id.d/interview.md"
expect "done 1.1" 0 'Current: 1.2' 'done' "$id" 1.1
echo "reqs" > "$t/d/aide-manager/$id.d/restated.md"
expect "1.2 needs approval" 1 'needs the user' 'done' "$id" 1.2
expect "1.2 with approval" 0 'Current: 1.3' 'done' "$id" 1.2 --approved
expect "1.3 text shows the steps" 0 'Add a rule only when' next "$id"
echo "no id here" > "$t/d/aide-manager/$id.d/ids.txt"
expect "1.3 refuses text with no id" 1 'names no requirement id' 'done' "$id" 1.3
expect "summary" 0 'steps done' summary "$id"
n=$(sh "$HERE/workflow.sh" summary "$id" | wc -l | tr -d ' ')
[ "$n" -le 12 ] || { echo "FAIL summary has $n lines"; bad=1; }

# skip needs a yes, and a scribe report must be named for its task (steps 2.2)
for s in 1.3 1.4 2.1; do python3 -I "$STAFF" wf-add "$id" "$s" no x; done
d=$t/d/aide-manager/$id.d
printf 'SKIPPED: no web\n' > "$d/skip.md"
expect "2.2 skip needs a yes" 1 'needs the user' 'done' "$id" 2.2 --evidence "$d/skip.md"
expect "2.2 skip with a yes" 0 'Current: 2.3' 'done' "$id" 2.2 --evidence "$d/skip.md" --approved
expect "2.3 after a skip has no site" 0 'No site to add' next "$id"

# run and files
expect "run dry" 0 'would run' run "$id" --dry-run -- echo hi
expect "run ok" 0 'exit: 0' run "$id" -- echo hi
expect "run failing command" 1 'command failed' run "$id" -- false
[ "$(tail -n 1 "$d/run.log")" = 'exit: 1' ] || { echo "FAIL run.log exit line"; bad=1; }
r=$t/repo
mkdir -p "$r" && git -C "$r" init -q 2>/dev/null
rc=0; out=$(AIDE_FILES_REPO=$r sh "$HERE/workflow.sh" files "$id" 2>&1) || rc=$?
if [ "$rc" = 1 ] && printf '%s' "$out" | grep -q 'no changed file'; then echo "ok   files with no change"
else echo "FAIL files with no change: $out"; bad=1; fi
echo x > "$r/new.txt"
rc=0; out=$(AIDE_FILES_REPO=$r sh "$HERE/workflow.sh" files "$id" 2>&1) || rc=$?
if [ "$rc" = 0 ] && grep -qx 'new.txt' "$d/build.txt"; then echo "ok   files writes build.txt"
else echo "FAIL files: $out"; bad=1; fi

# 4.3: a TODO-AIDE marker is refused in a built file but not in a template
for s in 2.3 3.1 3.2 3.3 3.4 3.5 4.1 4.2; do python3 -I "$STAFF" wf-add "$id" "$s" no x; done
mkdir -p "$t/w/templates"
mk=TODO-AIDE
printf '%s: x\n' "$mk" > "$t/w/templates/a.md"; printf '%s: x\n' "$mk" > "$t/w/b.md"
printf '%s\n' "$t/w/templates/a.md" > "$d/build.txt"
expect "4.3 allows a marker in a template" 0 'Current: 4.4' 'done' "$id" 4.3
python3 -I -c 'import sqlite3,sys; c=sqlite3.connect(sys.argv[1]); c.execute("DELETE FROM step WHERE task_id=? AND kind=? AND path=?", (sys.argv[2], "build", "4.3")); c.commit()' "$t/state/staff.db" "$id"
printf '%s\n' "$t/w/b.md" > "$d/build.txt"
expect "4.3 refuses a marker in a built file" 1 'marker TODO-AIDE left' 'done' "$id" 4.3

[ "$bad" = 0 ] && echo "all workflow tests pass"
exit "$bad"
