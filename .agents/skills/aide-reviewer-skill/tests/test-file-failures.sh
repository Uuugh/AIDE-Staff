#!/bin/sh
# test-file-failures.sh - tests of file-failures.sh with a stub run_job.py and a temporary database.
set -u
HERE=$(cd -- "$(dirname -- "$0")" && pwd)
S=$HERE/../scripts/file-failures.sh
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT INT TERM
pass=0 fail=0
ck() { if [ "$2" = "$3" ]; then pass=$((pass + 1)); else fail=$((fail + 1)); echo "FAIL $1: got $3, want $2"; fi; }
has() { if grep -q -- "$2" "$3"; then pass=$((pass + 1)); else fail=$((fail + 1)); echo "FAIL $1: no '$2'"; fi; }

AIDE_STAFF_DB="$T/staff.db"; AIDE_JOB_PY="$T/run_job.py"; export AIDE_STAFF_DB AIDE_JOB_PY
# stub run_job.py: record arguments, insert a backlog job into the temporary database
cat >"$T/run_job.py" <<'PY'
import os, sqlite3, sys
a = sys.argv[1:]
open(os.path.join(os.path.dirname(__file__), 'calls'), 'a').write(' '.join(a) + '\n')
t = a[a.index('--title') + 1]
c = sqlite3.connect(os.environ['AIDE_STAFF_DB'])
c.execute("INSERT INTO jobs(title, status) VALUES (?, 'backlog')", (t,))
c.commit()
print('job: %d' % c.execute('select max(job_id) from jobs').fetchone()[0])
PY
python3 -I -c "
import sqlite3,sys;c=sqlite3.connect(sys.argv[1]);c.execute('CREATE TABLE jobs(job_id INTEGER PRIMARY KEY,title TEXT,status TEXT)');c.commit()" "$T/staff.db"
calls() { [ -f "$T/calls" ] && grep -c "^dispatch " "$T/calls" || echo 0; }

printf 'FAIL R52 a/SKILL.md: line 10: too long\nFAIL R50 b/SKILL.md: line 3: capital\nFAIL R52 c/SKILL.md: line 4: long\nJUDGE R1: a rule\nNOCHECK /x\nresult=fail fail=3\n' >"$T/in"
sh "$S" --dry-run --stdin <"$T/in" >"$T/o" 2>&1; ck dry-exit 0 $?
has dry "would file: Review report $(date +%F): 3 failures" "$T/o"; ck dry-none 0 "$(calls)"
sh "$S" --report /r/full.md --stdin <"$T/in" >"$T/o" 2>&1; ck file-exit 0 $?
has file "filed: Review report $(date +%F): 3 failures" "$T/o"; ck file-one 1 "$(calls)"
has args "--status backlog --agent aide-manager --skill aide-manager-skill-build-skill --type code --difficulty 1 --title Review report $(date +%F): 3 failures --assignment The report /r/full.md lists every FAIL line." "$T/calls"
has args2 "Fix them, then re-run the review" "$T/calls"
sh "$S" --stdin <"$T/in" >"$T/o" 2>&1; ck again-exit 0 $?
has again "skip: open review report job 1 (current failures: 3)" "$T/o"; ck again-none 1 "$(calls)"
printf 'JUDGE R1: a rule\nNOCHECK /x\nresult=judge\n' >"$T/in2"
sh "$S" --stdin <"$T/in2" >"$T/o" 2>&1; ck judge-exit 0 $?; ck judge-none 1 "$(calls)"
has nofail "no FAIL: nothing filed" "$T/o"
sh "$S" --list >"$T/o" 2>&1; ck list-exit 0 $?
has list "Review report $(date +%F): 3 failures" "$T/o"; has count "open review jobs: 1" "$T/o"
sh "$S" >"$T/o" 2>&1; ck no-args 2 $?
sh "$S" --bogus >"$T/o" 2>&1; ck bad-option 2 $?
sh "$S" --report >"$T/o" 2>&1; ck report-arg 2 $?
sh "$S" --stdin x </dev/null >"$T/o" 2>&1; ck stdin-target 2 $?
sh "$S" --list x >"$T/o" 2>&1; ck list-arg 2 $?
sh "$S" --help >"$T/o" 2>&1; ck help 0 $?; has help Usage "$T/o"
AIDE_STAFF_DB=$T/none.db sh "$S" --list >"$T/o" 2>&1; ck no-db 1 $?
echo "pass=$pass fail=$fail"
[ "$fail" -eq 0 ]
