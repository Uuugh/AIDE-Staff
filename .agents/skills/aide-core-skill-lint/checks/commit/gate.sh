#!/bin/sh
# rules: R158
# f, root and rel are set by setup in lib.sh.
# shellcheck disable=SC2154
set -eu
# shellcheck source=/dev/null
. "$(dirname -- "$0")/../lib.sh"
setup "$@"
[ -f "$f" ] || na
case $rel in *aide-core/scripts/commit.sh) ;; *) na ;; esac
# Without --approved, commit.sh must only show what it would do: no commit is made.
t=$(mktemp -d) || fail "mktemp failed"
trap 'rm -rf "$t"' EXIT
git -C "$t" init -q . || fail "git init failed"
git -C "$t" config user.email gate@test.invalid
git -C "$t" config user.name gate
echo a > "$t/f" && git -C "$t" add f && git -C "$t" commit -qm one
echo b >> "$t/f"
before=$(git -C "$t" rev-list --count HEAD)
out=$(sh "$f" commit -m two --repo "$t" 2>&1 </dev/null) || :
after=$(git -C "$t" rev-list --count HEAD)
[ "$before" = "$after" ] || fail "commit.sh committed without --approved"
printf '%s\n' "$out" | grep -q 'dry-run' || fail "commit.sh did not show a dry run without --approved"
