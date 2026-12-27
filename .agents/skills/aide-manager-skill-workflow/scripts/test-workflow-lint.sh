#!/bin/sh
# test-workflow-lint.sh - test workflow-lint.sh with bad input in a scratch office.
# Shell: POSIX sh. Needs: mktemp, mkdir, printf, rm, grep.
set -eu
here=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
lint=$here/workflow-lint.sh
root=$(mktemp -d)
trap 'rm -rf "$root"' EXIT HUP INT TERM
sk=$root/.agents/skills
mkdir -p "$sk"
failed=0

# mk: make a skill folder with a SKILL.md in the scratch tree.
mk() { mkdir -p "$sk/$1"; printf -- '---\nname: %s\n---\n' "$1" > "$sk/$1/SKILL.md"; }
expect() { # label want-exit want-text name
  out=$(sh "$lint" --root "$root" "$4" 2>&1) && rc=0 || rc=$?
  if [ "$rc" -ne "$2" ] || { [ -n "$3" ] && ! printf '%s' "$out" | grep -q -- "$3"; }; then
    printf 'FAIL  %s (rc=%s)\n%s\n' "$1" "$rc" "$out"; failed=$((failed + 1))
  else printf 'ok    %s\n' "$1"; fi
}
# top: write a valid top file in the scratch tree.
top() { printf '1. Restate\n2. Do the work\n3. Check\n4. Return [gate]\n' > "$sk/workflow.txt"; }

top
mk aide-a;      printf '2.1. Add one\n2.2. Ask [gate]\n' > "$sk/aide-a/workflow.txt"
mk aide-a-skill; printf '2.1.1. Under the step of the parent\n2.1.2. And another\n2.3. After step 2\n' > "$sk/aide-a-skill/workflow.txt"
mk aide-a-skill-b; printf '2.1.1.1. Under a step of the skill above\n3.1. After step 3\n' > "$sk/aide-a-skill-b/workflow.txt"
mk aide-nofile
mk aide-flat;   printf 'Workflow of aide-flat. Source: x.\n1. Do it\n' > "$sk/aide-flat/workflow.txt"
mk aide-title;  printf 'Steps of the skill\n2.1. Do it\n' > "$sk/aide-title/workflow.txt"
mk aide-comment; printf '2.1. Do it\n# note\n' > "$sk/aide-comment/workflow.txt"
mk aide-blank;  printf '2.1. Do it\n\n2.2. Next\n' > "$sk/aide-blank/workflow.txt"
mk aide-plain;  printf '1. Do it\n' > "$sk/aide-plain/workflow.txt"
mk aide-noparent; printf '2.1.1. Do it\n' > "$sk/aide-noparent/workflow.txt"
mk aide-unordered; printf '2.2. B\n2.1. A\n' > "$sk/aide-unordered/workflow.txt"
mk aide-twice;  printf '2.1. A\n2.1. B\n' > "$sk/aide-twice/workflow.txt"
mk aide-zero;   printf '2.01. A\n' > "$sk/aide-zero/workflow.txt"
mk aide-gatemid; printf '2.1. A [gate] b\n' > "$sk/aide-gatemid/workflow.txt"
mk aide-gateonly; printf '2.1. [gate]\n' > "$sk/aide-gateonly/workflow.txt"
mk aide-sub;    printf '2.1. Load aide-a\n' > "$sk/aide-sub/workflow.txt"
mk aide-path;   printf '2.1. Read aide-a/SKILL.md\n' > "$sk/aide-path/workflow.txt"
mk aide-dup;    printf '2.1. Same as the parent\n' > "$sk/aide-dup/workflow.txt"
mk aide-dup-skill; printf '2.1. The parent aide-dup has 2.1\n' > "$sk/aide-dup-skill/workflow.txt"

expect 'good file passes' 0 'workflow-lint: 0 FAIL' aide-a
expect 'child uses parent step of an ancestor' 0 'workflow-lint: 0 FAIL' aide-a-skill
expect 'second level child passes' 0 'workflow-lint: 0 FAIL' aide-a-skill-b
expect 'top passes' 0 'workflow-lint: 0 FAIL' top
expect 'skill with no workflow adds nothing' 0 'workflow-lint: 0 FAIL' aide-nofile
expect 'flat file is INFO' 0 'INFO  aide-flat flat' aide-flat
expect 'title line in new format' 1 'line 1 is not' aide-title
expect 'comment line' 1 'line 2 is not' aide-comment
expect 'blank line' 1 'line 2 is not' aide-blank
expect 'plain number below the top' 1 'plain number' aide-plain
expect 'parent step missing' 1 'no step 2.1 above' aide-noparent
expect 'numbers fall' 1 'order:' aide-unordered
expect 'number twice' 1 'twice' aide-twice
expect 'leading zero' 1 'leading zero' aide-zero
expect 'gate not last' 1 'gate:' aide-gatemid
expect 'gate without text' 1 'gate:' aide-gateonly
expect 'load of a skill' 1 'D112' aide-sub
expect 'read of a file path is no call' 0 'workflow-lint: 0 FAIL' aide-path
expect 'number used above in the chain' 1 'used by a workflow above' aide-dup-skill
expect 'no such skill' 2 '' aide-nothing
expect 'bad option' 2 'unknown option' --bogus
expect 'path in name' 2 'bad name' ../x

# A top file that is not the four steps fails.
printf '1. A\n2. B\n3. C\n' > "$sk/workflow.txt"
expect 'top with three steps' 1 'top:' top
printf '1. A\n2. B\n3. C\n4. D\n' > "$sk/workflow.txt"
expect 'top without gate on step 4' 1 'top:' top
top

out=$(sh "$lint" --root "$root" --all 2>&1) && rc=0 || rc=$?
if [ "$rc" -eq 1 ] && printf '%s' "$out" | grep -q 'aide-twice'; then printf 'ok    --all reports a bad file\n'
else printf 'FAIL  --all reports a bad file (rc=%s)\n' "$rc"; failed=$((failed + 1)); fi
if printf '%s' "$out" | grep -q 'MISSING'; then printf 'FAIL  --all lists missing files\n'; failed=$((failed + 1)); fi
[ ! -f "$sk/aide-nofile/workflow.txt" ] || { printf 'FAIL  --all created a file\n'; failed=$((failed + 1)); }
[ "$failed" -eq 0 ]
