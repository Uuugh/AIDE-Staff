#!/bin/sh
# test-review.sh - tests of review.sh: good input, bad input, read-only behaviour.
set -u
HERE=$(cd -- "$(dirname -- "$0")" && pwd)
R=$HERE/../scripts/review.sh
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT INT TERM
pass=0 fail=0
ck() { # name expected-exit actual-exit
  if [ "$2" = "$3" ]; then pass=$((pass + 1)); else fail=$((fail + 1)); echo "FAIL $1: exit $3, want $2"; fi
}
has() { # name text file
  if grep -q -- "$2" "$3"; then pass=$((pass + 1)); else fail=$((fail + 1)); echo "FAIL $1: no '$2'"; fi
}

sh "$R" >"$T/o" 2>&1; ck no-args 2 $?
sh "$R" --bogus x >"$T/o" 2>&1; ck bad-option 2 $?
sh "$R" --root /no/such/dir x >"$T/o" 2>&1; ck bad-root 2 $?
sh "$R" --help >"$T/o" 2>&1; ck help 0 $?; has help Usage "$T/o"
sh "$R" /no/such/file >"$T/o" 2>&1; ck missing-target 1 $?
has missing-target NOCHECK "$T/o"; has missing-target "result=incomplete" "$T/o"
sh "$R" aide-coder-skill-dart-flutter >"$T/o" 2>&1; has bare-name "result=judge" "$T/o"
sh "$R" no-such-skill-name >"$T/o" 2>&1; has bare-name-missing NOCHECK "$T/o"
printf 'plain text\n' >"$T/x.txt"
sh "$R" "$T/x.txt" >"$T/o" 2>&1; ck plain-file 0 $?
has plain-file "result=judge" "$T/o"
# a skill with a bad name field must give FAIL with an id and exit 1
mkdir -p "$T/root/.agents/skills/aide-bad"
printf -- '---\nname: wrong\ndescription: x\n---\n# Bad\n' >"$T/root/.agents/skills/aide-bad/SKILL.md"
sh "$R" --root "$T/root" "$T/root/.agents/skills/aide-bad" >"$T/o" 2>&1; ck bad-skill 1 $?
has bad-skill '^FAIL R[0-9]*' "$T/o"; has bad-skill 'result=fail' "$T/o"
# read-only: the target is unchanged
before=$(cksum <"$T/root/.agents/skills/aide-bad/SKILL.md")
sh "$R" --root "$T/root" "$T/root/.agents/skills/aide-bad" >/dev/null 2>&1
after=$(cksum <"$T/root/.agents/skills/aide-bad/SKILL.md")
if [ "$before" = "$after" ]; then pass=$((pass + 1)); else fail=$((fail + 1)); echo "FAIL read-only"; fi
# the reviewer's own skill: JUDGE lines carry rule text
sh "$R" "$HERE/.." >"$T/o" 2>&1; has own-skill '^JUDGE R[0-9]*: ' "$T/o"
echo "pass=$pass fail=$fail"
[ "$fail" -eq 0 ]
