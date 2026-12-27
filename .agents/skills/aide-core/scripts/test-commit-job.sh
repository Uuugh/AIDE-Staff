#!/bin/sh
# test-commit-job.sh - checks commit.sh commit --job N, with a temporary staff.db and a temporary git repo.
# Never touches a real repo or the real staff.db (AIDE_STATE_DIR points to a temporary folder).
set -eu
here=$(cd "$(dirname "$0")" && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
fail=0
mkdir -p "$tmp/state" "$tmp/repo"
python3 -I -c "
import sqlite3, sys
c = sqlite3.connect(sys.argv[1])
c.execute('create table jobs(job_id integer primary key, title text)')
c.execute('insert into jobs values(7, \"Fix the  widget\")')
c.commit()
" "$tmp/state/staff.db"
git -C "$tmp/repo" init -q
git -C "$tmp/repo" -c user.name=t -c user.email=t@example.invalid commit -q --allow-empty -m base
echo change > "$tmp/repo/f.txt"
before=$(git -C "$tmp/repo" rev-parse HEAD)

run() { AIDE_STATE_DIR=$tmp/state AIDE_LINT_CMD=true sh "$here/commit.sh" commit --repo "$tmp/repo" "$@" 2>&1; }
# check NAME WANT_EXIT WANT_TEXT -- ARGS
check() {
  name=$1; want=$2; text=$3; shift 4
  rc=0; out=$(run "$@") || rc=$?
  if [ "$rc" -eq "$want" ] && printf '%s\n' "$out" | grep -qF -- "$text"; then echo "ok: $name"
  else echo "FAIL: $name: exit $rc (want $want), want text '$text', got: $out"; fail=1; fi
}
check "job message built from title" 0 "Job 7: Fix the widget" -- --job 7
check "job and -m refused" 2 "exclude each other" -- --job 7 -m x
check "unknown job refused" 1 "job 99 not found" -- --job 99
check "non-numeric job refused" 2 "needs a job number" -- --job abc
check "job with step appends text" 0 "Job 7: Fix the widget - commit and push" -- --job 7 --step "commit and push"
check "step without job refused" 2 "--step needs --job N" -- --step "x"
check "step with -m refused" 2 "--step cannot be used with -m" -- --job 7 --step "x" -m "plain"
check "old -m path unchanged" 0 "PROPOSED COMMIT MESSAGE:" -- -m "plain message"
check "empty step refused" 2 "the --step text is empty" -- --job 7 --step "   "
check "no message refused" 2 "commit needs -m MESSAGE or --job N" --
after=$(git -C "$tmp/repo" rev-parse HEAD)
if [ "$before" = "$after" ]; then echo "ok: dry run commits nothing"; else echo "FAIL: HEAD changed"; fail=1; fi
exit $fail
