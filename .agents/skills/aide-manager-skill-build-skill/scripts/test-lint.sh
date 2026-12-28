#!/bin/sh
# test-lint.sh - tests of lint-skills.sh, lint-common.sh and lint-all.sh in a scratch folder. POSIX sh.
# Exit codes: 0 all pass, 1 a test failed, 2 usage error.
set -eu

case ${1:-} in
  '') ;;
  -h | --help) echo "Usage: test-lint.sh   Run the tests of the three linters. Exit 0 pass, 1 fail, 2 usage error."; exit 0 ;;
  *) echo "test-lint.sh: takes no argument" >&2; exit 2 ;;
esac

HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
t=$(mktemp -d)
trap 'rm -rf "$t"' EXIT
mkdir -p "$t/.agents/skills/aide-ok" "$t/.agents/skills/aide-bad" "$t/.agents/agents"
printf -- '---\nname: aide-ok\ndescription: "Use when a test needs it."\n---\n\n# Ok\n\nRun the script. Reason: it is short.\n' > "$t/.agents/skills/aide-ok/SKILL.md"
printf -- '---\nname: aide-other\ndescription: "d"\n---\n\n# Bad\n' > "$t/.agents/skills/aide-bad/SKILL.md"
echo '# agents' > "$t/AGENTS.md"
bad=0

# expect LABEL RC PATTERN SCRIPT ARGS...
expect() {
  label=$1 want=$2 pat=$3 script=$4
  shift 4
  rc=0
  out=$(sh "$HERE/$script" --root "$t" "$@" 2>&1) || rc=$?
  if [ "$rc" = "$want" ] && printf '%s\n' "$out" | grep -q -- "$pat"; then echo "ok   $label"
  else echo "FAIL $label (rc=$rc, wanted $want and '$pat'): $out"; bad=1; fi
}

for s in lint-skills.sh lint-common.sh lint-all.sh; do expect "$s help" 0 'Usage' "$s" --help; done
for s in lint-skills.sh lint-common.sh lint-all.sh; do expect "$s unknown option" 2 'Usage' "$s" --zap; done
expect "skills: a good skill" 0 'fail=0' lint-skills.sh aide-ok
expect "skills: name differs from the folder" 1 'FAIL' lint-skills.sh aide-bad
expect "skills: missing skill" 1 'FAIL' lint-skills.sh aide-nope
# Name pattern (R262): underscores and camel case inside a word pass; bad joins fail.
mk_skill() { # NAME: a skill folder whose name field is NAME
  mkdir -p "$t/.agents/skills/$1"
  printf -- '---\nname: %s\ndescription: "Use when a test needs it."\n---\n\n# S\n\nRun it. Reason: a test.\n' "$1" > "$t/.agents/skills/$1/SKILL.md"
}
for n in aide-dart_flutter aide-checkJobs aide-assistant-skill-check_jobs aide-core-skill-run-job; do
  mk_skill "$n"
  expect "skills: name $n is good" 0 'name pattern' lint-skills.sh --verbose "$n"
done
for n in aide-bad--name aide-bad__name aide-trailing- aide-under_ aide-a_-b aide-x.y "aide-$(printf '%060d' 0 | tr 0 a)"; do
  mk_skill "$n"
  expect "skills: name $n breaks the pattern" 1 'breaks the R262' lint-skills.sh "$n"
done
printf 'You MUST do this now.\n' >> "$t/.agents/skills/aide-ok/SKILL.md"
expect "common: a capital word warns" 0 'capital word' lint-common.sh
expect "all: a failing skill" 1 'fail=[1-9]' lint-all.sh

# R256 in lint-all: a missing comment is a WARN; good samples give no WARN; no FAIL.
r="$t/r256"
mkdir -p "$r/.agents/skills/aide-r256/scripts"
printf -- '---\nname: aide-r256\ndescription: "Use when a test needs it."\n---\n\n# R\n\nRun it. Reason: a test.\n' > "$r/.agents/skills/aide-r256/SKILL.md"
printf '#!/usr/bin/env python3\n# Add two numbers.\ndef add(a, b):\n    return a + b\n' > "$r/.agents/skills/aide-r256/scripts/good.py"
printf 'import sys\n\n\ndef add(a, b):\n    return a + b\n' > "$r/.agents/skills/aide-r256/scripts/bad.py"
printf '#!/bin/sh\n# Say hi.\nhi() {\n  echo hi\n}\n' > "$r/.agents/skills/aide-r256/scripts/good.sh"
printf '#!/bin/sh\nhi() {\n  echo hi\n}\n' > "$r/.agents/skills/aide-r256/scripts/bad.sh"
rc=0
out=$(sh "$HERE/lint-all.sh" --root "$r" 2>&1) || rc=$?
if [ "$rc" = 0 ] \
  && printf '%s\n' "$out" | grep -q 'WARN  R256 .*bad\.py' \
  && printf '%s\n' "$out" | grep -q 'WARN  R256 .*bad\.sh' \
  && ! printf '%s\n' "$out" | grep -q 'WARN  R256 .*good\.' \
  && printf '%s\n' "$out" | grep -q 'fail=0'; then
  echo "ok   all: R256 misses are WARN, good samples have none, fail=0"
else
  echo "FAIL all: R256 WARN (rc=$rc): $out"; bad=1
fi

# R256 by change: a bad script that this branch changes is a FAIL; an old bad script is a WARN;
# a good changed script gives no line. The scratch repo has main (old files) and job (changed files).
g="$t/r256git"
mkdir -p "$g/.agents/skills/aide-r256/scripts"
cp "$r/.agents/skills/aide-r256/SKILL.md" "$g/.agents/skills/aide-r256/SKILL.md"
cp "$r/.agents/skills/aide-r256/scripts/bad.py" "$g/.agents/skills/aide-r256/scripts/bad.py"
git -C "$g" init -q -b main
git -C "$g" add -A
git -C "$g" -c user.email=test@test.invalid -c user.name=test commit -qm base
git -C "$g" switch -q -c job
cp "$r/.agents/skills/aide-r256/scripts/bad.sh" "$g/.agents/skills/aide-r256/scripts/bad.sh"
cp "$r/.agents/skills/aide-r256/scripts/good.py" "$g/.agents/skills/aide-r256/scripts/good.py"
cp "$r/.agents/skills/aide-r256/scripts/good.sh" "$g/.agents/skills/aide-r256/scripts/good.sh"
git -C "$g" add -A
git -C "$g" -c user.email=test@test.invalid -c user.name=test commit -qm change
rc=0
out=$(sh "$HERE/lint-all.sh" --root "$g" 2>&1 </dev/null) || rc=$?
if [ "$rc" = 1 ] \
  && printf '%s\n' "$out" | grep -q 'FAIL  R256 .*scripts/bad\.sh' \
  && printf '%s\n' "$out" | grep -q 'WARN  R256 .*scripts/bad\.py' \
  && ! printf '%s\n' "$out" | grep -q 'R256 .*good\.' \
  && printf '%s\n' "$out" | grep -q 'fail=1'; then
  echo "ok   all: a changed bad script is FAIL, an old one WARN, a changed good one silent"
else
  echo "FAIL all: R256 by change (rc=$rc): $out"; bad=1
fi

[ "$bad" = 0 ] && echo "all lint tests pass"
exit "$bad"
