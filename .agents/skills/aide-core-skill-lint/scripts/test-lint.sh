#!/bin/sh
# test-lint.sh - tests of lint.sh for a folder argument and a path with no check. POSIX sh.
set -eu

case ${1:-} in
  '') ;;
  -h | --help) echo "Usage: test-lint.sh   Runs lint.sh on a scratch workspace. Exit 0 pass, 1 fail, 2 usage error."; exit 0 ;;
  *) echo "test-lint.sh: takes no argument" >&2; exit 2 ;;
esac

HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
t=$(mktemp -d)
trap 'rm -rf "$t"' EXIT
s=$t/.agents/skills/aide-t
mkdir -p "$s" "$t/.agents/skills/plain"
printf -- '---\nname: aide-t\ndescription: d\n---\n# T\n\nYou MUST do it.\n' > "$s/SKILL.md"
echo 'a: 1' > "$t/x.yaml"
bad=0

# expect LABEL RC PATTERN PATH...
expect() {
  label=$1 want=$2 pat=$3
  shift 3
  rc=0
  out=$(cd "$t" && sh "$HERE/lint.sh" --root "$t" "$@" 2>&1) || rc=$?
  if [ "$rc" = "$want" ] && printf '%s\n' "$out" | grep -q -- "$pat"; then
    echo "ok   $label"
  else
    echo "FAIL $label (rc=$rc, wanted $want and '$pat')"
    bad=1
  fi
}

mkdir -p "$t/docs"
echo x > "$t/docs/AIDE-x-Handoff.txt"
echo x > "$t/.agents/aide-lost-handoff.md"
expect "handoff outside .agents" 1 '^FAIL R115 docs/AIDE-x-Handoff.txt'
expect "lost handoff is a misplaced agent file" 1 '^FAIL R77 .agents/aide-lost-handoff.md'
expect "skill folder runs the SKILL.md checks" 1 '^FAIL R255 .agents/skills/aide-t/SKILL.md' .agents/skills/aide-t
expect "skill folder with slash" 1 '^FAIL R255 ' .agents/skills/aide-t/
expect "path with ./" 1 '^FAIL R255 ' ./.agents/skills/aide-t/SKILL.md
expect "parent folder" 1 '^FAIL R255 ' .agents/skills
expect "file with no check" 1 '^NOCHECK x.yaml' x.yaml
expect "folder with no check" 1 '^NOCHECK .agents/skills/plain' .agents/skills/plain
exit "$bad"
