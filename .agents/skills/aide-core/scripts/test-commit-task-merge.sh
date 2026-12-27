#!/bin/sh
# test-commit-task-merge.sh - checks commit.sh task merge on a scratch repo with a bare origin.
# Never touches a real repo or the real staff.db.
# Verifies: merge --no-ff "Merge BRANCH", push main, LOCAL branch deleted, REMOTE branch kept,
# main has a merge commit, secret gate still blocks a fake key, and worktree flow works.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
fail=0

pass() { echo "ok: $1"; }
bad() { echo "FAIL: $1"; fail=1; }

# Make a scratch repo with a bare origin and an initial main commit.
make_repo() {
  rm -rf "$tmp/origin.git" "$tmp/repo" "$tmp/wt"
  git init -q --bare "$tmp/origin.git"
  git init -q -b main "$tmp/repo"
  git -C "$tmp/repo" config user.name t
  git -C "$tmp/repo" config user.email t@example.invalid
  echo base > "$tmp/repo/base.txt"
  git -C "$tmp/repo" add -A
  git -C "$tmp/repo" commit -q -m base
  git -C "$tmp/repo" remote add origin "$tmp/origin.git"
  git -C "$tmp/repo" push -q -u origin main
}

# 1) task merge from the shared clone: remote branch kept, local gone, merge commit on main.
make_repo
git -C "$tmp/repo" checkout -q -b task/demo
echo one > "$tmp/repo/one.txt"
git -C "$tmp/repo" add -A
git -C "$tmp/repo" commit -q -m "step one"
git -C "$tmp/repo" push -q -u origin task/demo
echo two > "$tmp/repo/two.txt"
git -C "$tmp/repo" add -A
git -C "$tmp/repo" commit -q -m "step two"
git -C "$tmp/repo" push -q -u origin task/demo

out=$(AIDE_LINT_CMD=true sh "$here/commit.sh" task merge --repo "$tmp/repo" 2>&1) || { bad "task merge failed: $out"; }

# local branch gone
if git -C "$tmp/repo" show-ref --verify --quiet refs/heads/task/demo; then
  bad "local task/demo still exists"
else
  pass "local task/demo deleted"
fi

# remote branch still exists (history kept)
if git --git-dir="$tmp/origin.git" show-ref --verify --quiet refs/heads/task/demo; then
  pass "remote task/demo kept"
else
  bad "remote task/demo was deleted"
fi

# main has a merge commit with the expected message
msg=$(git -C "$tmp/repo" log -1 --format=%s main)
if [ "$msg" = "Merge task/demo" ]; then
  pass "main has merge commit message"
else
  bad "merge message: got '$msg'"
fi
parents=$(git -C "$tmp/repo" rev-list --parents -n 1 main | awk '{print NF-1}')
if [ "$parents" = "2" ]; then
  pass "main HEAD is a merge commit"
else
  bad "main HEAD parent count $parents (want 2)"
fi

# main pushed to origin
localh=$(git -C "$tmp/repo" rev-parse main)
remoteh=$(git --git-dir="$tmp/origin.git" rev-parse refs/heads/main)
if [ "$localh" = "$remoteh" ]; then
  pass "main pushed to origin"
else
  bad "main not pushed (local $localh remote $remoteh)"
fi

# 2) worktree flow: merge from a worktree of the job branch; worktree removed, remote kept.
make_repo
git -C "$tmp/repo" branch -q task/wt
git -C "$tmp/repo" worktree add -q -b /dev/null "$tmp/wt" task/wt 2>/dev/null || git -C "$tmp/repo" worktree add -q "$tmp/wt" task/wt
# ensure we are on task/wt in the worktree
git -C "$tmp/wt" checkout -q task/wt
echo wt > "$tmp/wt/wt.txt"
git -C "$tmp/wt" add -A
git -C "$tmp/wt" commit -q -m "wt step"
git -C "$tmp/wt" push -q -u origin task/wt

out=$(AIDE_LINT_CMD=true sh "$here/commit.sh" task merge --repo "$tmp/wt" 2>&1) || { bad "worktree task merge failed: $out"; }

if git -C "$tmp/repo" show-ref --verify --quiet refs/heads/task/wt; then
  bad "local task/wt still exists (worktree flow)"
else
  pass "local task/wt deleted (worktree flow)"
fi
if git --git-dir="$tmp/origin.git" show-ref --verify --quiet refs/heads/task/wt; then
  pass "remote task/wt kept (worktree flow)"
else
  bad "remote task/wt deleted (worktree flow)"
fi
if [ -d "$tmp/wt" ]; then
  # worktree dir may remain as empty shell on some systems? git worktree remove removes it.
  # but be tolerant: check git no longer lists it
  :
fi
if git -C "$tmp/repo" worktree list | grep -q "$tmp/wt"; then
  bad "worktree still registered"
else
  pass "worktree removed"
fi
msg=$(git -C "$tmp/repo" log -1 --format=%s main)
if [ "$msg" = "Merge task/wt" ]; then
  pass "worktree flow merged to main"
else
  bad "worktree flow merge message: $msg"
fi

# 3) secret gate still blocks a fake key (on a branch commit).
make_repo
git -C "$tmp/repo" checkout -q -b task/secret
# build a fake key without embedding the full marker as a single literal
p1='-----BEGIN '; p2='OPENSSH PRIVATE KEY-----'
printf '%s%s\nFAKE\n-----END OPENSSH PRIVATE KEY-----\n' "$p1" "$p2" > "$tmp/repo/id_test"
git -C "$tmp/repo" add -A
rc=0
out=$(AIDE_LINT_CMD=true sh "$here/commit.sh" commit --repo "$tmp/repo" -m "leak" --approved 2>&1) || rc=$?
if [ "$rc" -ne 0 ] && printf '%s\n' "$out" | grep -q "secret gate"; then
  pass "secret gate blocks fake key"
else
  bad "secret gate did not block (rc=$rc): $out"
fi

# 4) --job --step produces the expected message and push uses -u (remote branch exists).
make_repo
mkdir -p "$tmp/state"
python3 -I -c "
import sqlite3, sys
c = sqlite3.connect(sys.argv[1])
c.execute('create table jobs(job_id integer primary key, title text)')
c.execute('insert into jobs values(7, \"Fix the  widget\")')
c.commit()
" "$tmp/state/staff.db"
git -C "$tmp/repo" checkout -q -b task/step
echo a > "$tmp/repo/a.txt"
git -C "$tmp/repo" add -A
# dry-run shows message
out=$(AIDE_STATE_DIR=$tmp/state AIDE_LINT_CMD=true sh "$here/commit.sh" commit --repo "$tmp/repo" --job 7 --step "first part" 2>&1) || true
if printf '%s\n' "$out" | grep -qF "Job 7: Fix the widget - first part"; then
  pass "job+step message"
else
  bad "job+step message missing: $out"
fi
# real commit (approved) pushes and sets upstream
out=$(AIDE_STATE_DIR=$tmp/state AIDE_LINT_CMD=true sh "$here/commit.sh" commit --repo "$tmp/repo" --job 7 --step "first part" --approved 2>&1) || { bad "commit --job --step failed: $out"; }
if git --git-dir="$tmp/origin.git" show-ref --verify --quiet refs/heads/task/step; then
  pass "commit pushed branch to origin (-u)"
else
  bad "branch not pushed to origin"
fi
# upstream set
up=$(git -C "$tmp/repo" rev-parse --abbrev-ref --symbolic-full-name '@{u}' 2>/dev/null || true)
if [ "$up" = "origin/task/step" ]; then
  pass "upstream set"
else
  bad "upstream not set: $up"
fi

exit $fail
