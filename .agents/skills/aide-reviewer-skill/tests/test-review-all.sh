#!/bin/sh
# test-review-all.sh - tests of review-all.sh --full and --stale with stubs and a temporary state folder.
set -u
HERE=$(cd -- "$(dirname -- "$0")" && pwd)
S=$HERE/../scripts/review-all.sh
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT INT TERM
pass=0 fail=0
ck() { if [ "$2" = "$3" ]; then pass=$((pass + 1)); else fail=$((fail + 1)); echo "FAIL $1: got $3, want $2"; fi; }
has() { if grep -q -- "$2" "$3"; then pass=$((pass + 1)); else fail=$((fail + 1)); echo "FAIL $1: no '$2'"; fi; }

mkdir -p "$T/staff/.agents/skills/aide-x" "$T/staff/.agents/agents" "$T/office" "$T/state"
: >"$T/staff/.agents/agents/aide-y.md"; : >"$T/staff/.agents/skills/aide-x/SKILL.md"; printf 'z\n' >"$T/staff/compose.yaml"
git -C "$T/staff" init -q; git -C "$T/staff" add .
git -C "$T/office" init -q
printf 'a\n' >"$T/office/compose.yaml"; printf 'b\n' >"$T/office/run.sh"
git -C "$T/office" add . 
# stub review.sh: FAIL for aide-x, NOCHECK for compose.yaml
cat >"$T/review.sh" <<'SH'
for a in "$@"; do case $a in
  *aide-x) echo "FAIL R52 $a/SKILL.md: line 1: too long" ;;
  *.sh) echo "FAIL R50 $a: line 2: capital" ;;
  *compose.yaml) echo "NOCHECK $a" ;; esac; done
echo "result=fail fail=1 pass=0 judge=0 nocheck=0"
SH
# stub run_job.py: record the call, never touch a real database
cat >"$T/run_job.py" <<'PY'
import os, sys
open(os.path.join(os.path.dirname(__file__), 'calls'), 'a').write(' '.join(sys.argv[1:]) + '\n')
print('job: 1')
PY
python3 -I -c "
import sqlite3,sys;c=sqlite3.connect(sys.argv[1]);c.execute('CREATE TABLE jobs(job_id INTEGER PRIMARY KEY,title TEXT,status TEXT)');c.commit()" "$T/staff.db"
AIDE_REVIEW_SH=$T/review.sh AIDE_JOB_PY=$T/run_job.py AIDE_STAFF_DB=$T/staff.db
export AIDE_REVIEW_SH AIDE_JOB_PY AIDE_STAFF_DB
args="--root $T/staff --office $T/office --state $T/state"

# stale with no stamp
sh "$S" --stale --state "$T/state" >"$T/o" 2>&1; ck stale-missing 1 $?; has stale-missing STALE "$T/o"

# dry run writes and files nothing
# shellcheck disable=SC2086
sh "$S" --full --dry-run $args >"$T/o" 2>&1; ck dry-exit 0 $?
has dry-file "would file: Review report $(date +%F): 2 failures" "$T/o"; has dry-nocheck "compose.yaml" "$T/o"
ck dry-nocalls 0 "$([ -f "$T/calls" ] && wc -l <"$T/calls" || echo 0)"
ck dry-nostate 0 "$(find "$T/state" -type f | wc -l)"

# real run (stub run_job.py): files one job, writes report and stamp
# shellcheck disable=SC2086
sh "$S" --full $args >"$T/o" 2>&1; ck full-exit 0 $?
has full-filed "filed: Review report $(date +%F): 2 failures" "$T/o"; ck full-calls 1 "$(grep -c '^dispatch ' "$T/calls")"
ck full-stamp 1 "$([ -s "$T/state/last_full_review" ] && echo 1 || echo 0)"
has report-staff "AIDE-Staff (3 targets)" "$T/state/reviews/full-review-$(date +%F).md"
has report-office "AIDE-Office (2 targets)" "$T/state/reviews/full-review-$(date +%F).md"
has report-nocheck "^- .*compose.yaml" "$T/state/reviews/full-review-$(date +%F).md"
ck nocheck-both 2 "$(grep -c '^- .*compose.yaml' "$T/state/reviews/full-review-$(date +%F).md")"

# stale: fresh now, stale after 25 hours
sh "$S" --stale --state "$T/state" >"$T/o" 2>&1; ck fresh 0 $?; has fresh fresh "$T/o"
AIDE_NOW=$(( $(date +%s) + 90000 )) sh "$S" --stale --state "$T/state" >"$T/o" 2>&1; ck stale-old 1 $?; has stale-old STALE "$T/o"

# usage errors
sh "$S" --dry-run >"$T/o" 2>&1; ck dry-alone 2 $?
sh "$S" --full --stale >"$T/o" 2>&1; ck both 2 $?
sh "$S" --full --root "$T/staff" --office "$T/none" --state "$T/state" >"$T/o" 2>&1; ck no-office 1 $?
echo "pass=$pass fail=$fail"
[ "$fail" -eq 0 ]
