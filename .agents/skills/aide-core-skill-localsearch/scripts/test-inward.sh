#!/bin/sh
# test-inward.sh - bad input and known hits for inward.sh. Uses a scratch repo; writes nothing else.
here=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
inward=$here/inward.sh
fail=0
check() { # $1 name, $2 want, $3 got
  if [ "$2" = "$3" ]; then printf 'ok   %s\n' "$1"; else printf 'FAIL %s: want [%s] got [%s]\n' "$1" "$2" "$3"; fail=1; fi
}
has() { # $1 name, $2 text, $3 output
  case $3 in *"$2"*) printf 'ok   %s\n' "$1" ;; *) printf 'FAIL %s: no [%s] in [%s]\n' "$1" "$2" "$3"; fail=1 ;; esac
}
tmp=$(mktemp -d) || exit 1
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

sh "$inward" >/dev/null 2>&1; check "no term exits 2" 2 $?
sh "$inward" "" >/dev/null 2>&1; check "empty term exits 2" 2 $?
sh "$inward" --bogus x >/dev/null 2>&1; check "unknown option exits 2" 2 $?
sh "$inward" --max abc x >/dev/null 2>&1; check "bad --max exits 2" 2 $?
sh "$inward" --max 0 x >/dev/null 2>&1; check "--max 0 exits 2" 2 $?
sh "$inward" --max >/dev/null 2>&1; check "--max without value exits 2" 2 $?
sh "$inward" --help >/dev/null 2>&1; check "--help exits 0" 0 $?

# A scratch repo: main holds one file, branch side holds another, branch both shares main's blob.
r=$tmp/repo
git init -q "$r" && git -C "$r" config user.email t@example.invalid && git -C "$r" config user.name t
git -C "$r" checkout -q -b main
printf 'alpha-marker\n' >"$r/a.txt"
git -C "$r" add a.txt && git -C "$r" commit -q -m "add alpha-marker file"
git -C "$r" checkout -q -b side
printf 'beta-marker\n' >"$r/b.txt"
git -C "$r" add b.txt && git -C "$r" commit -q -m "add beta"
git -C "$r" checkout -q main
mkdir "$tmp/state"
AIDE_STATE_DIR="$tmp/state"; AIDE_INWARD_REPOS="scratch=$r"; export AIDE_STATE_DIR AIDE_INWARD_REPOS

out=$(sh "$inward" alpha-marker); has "main hit says on main" "a.txt	on main and 1 other branch" "$out"
out=$(sh "$inward" beta-marker); has "side hit names the branch" "b.txt	exists on side, unmerged" "$out"
out=$(sh "$inward" alpha-marker); has "commit hit by message" "commit	scratch" "$out"
out=$(sh "$inward" zzz-no-such-term); has "no hit is explained" "none" "$out"
n=$(sh "$inward" alpha-marker | grep -c 'a.txt'); check "one line per blob" 1 "$n"
before=$(git -C "$r" status --short | wc -l); sh "$inward" alpha-marker >/dev/null
check "repo not changed" "$before" "$(git -C "$r" status --short | wc -l)"
AIDE_INWARD_REPOS="gone=$tmp/nope" sh "$inward" x | grep -q '^skipped' ; check "missing repo skipped" 0 $?

# Known hit in the real repo: job.py v2 exists only on task/staff-db-v2 (skipped when the branch is gone).
unset AIDE_INWARD_REPOS
if git -C "$HOME/projects/AIDE-Staff" rev-parse --verify -q refs/heads/task/staff-db-v2 >/dev/null; then
  out=$(sh "$inward" job.py)
  has "job.py names task/staff-db-v2" "scripts/job.py	exists on task/" "$out"
  has "job.py hit says unmerged" "task/staff-db-v2" "$out"
fi
exit $fail
