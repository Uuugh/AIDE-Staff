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
top() { printf '1000. Restate\n2000. Do the work\n3000. Check\n4000. Return [gate]\n' > "$sk/workflow.txt"; }

top
mk aide-a;       printf '1100. Add one\n1200. Ask [gate]\n2100. Build\n' > "$sk/aide-a/workflow.txt"
mk aide-a-skill; printf '1110. A step\n1120. Another\n1210. After\n1250. Another after 1200\n' > "$sk/aide-a-skill/workflow.txt"
mk aide-a-skill-b; printf '1111. Under the step\n1121. And more\n' > "$sk/aide-a-skill-b/workflow.txt"
mk aide-a-skill-b-c; printf '1112. Deeper\n1121. Same number as the level above\n' > "$sk/aide-a-skill-b-c/workflow.txt"
mk aide-nofile
mk aide-flat;    printf 'Workflow of aide-flat. Source: x.\n1. Do it\n' > "$sk/aide-flat/workflow.txt"
mk aide-title;   printf 'Steps of the skill\n1100. Do it\n' > "$sk/aide-title/workflow.txt"
mk aide-comment; printf '1100. Do it\n# note\n' > "$sk/aide-comment/workflow.txt"
mk aide-blank;   printf '1100. Do it\n\n1200. Next\n' > "$sk/aide-blank/workflow.txt"
mk aide-plain;   printf '1. Do it\n' > "$sk/aide-plain/workflow.txt"
mk aide-decimal; printf '1100.5. Do it\n' > "$sk/aide-decimal/workflow.txt"
mk aide-late;    printf '4100. After the return\n' > "$sk/aide-late/workflow.txt"
mk aide-early;   printf '500. Before the first step\n' > "$sk/aide-early/workflow.txt"
mk aide-unordered; printf '1200. B\n1100. A\n' > "$sk/aide-unordered/workflow.txt"
mk aide-twice;   printf '1100. A\n1100. B\n' > "$sk/aide-twice/workflow.txt"
mk aide-zero;    printf '01100. A\n' > "$sk/aide-zero/workflow.txt"
mk aide-topnum;  printf '2000. A top number in a skill\n' > "$sk/aide-topnum/workflow.txt"
mk aide-gatemid; printf '1100. A [gate] b\n' > "$sk/aide-gatemid/workflow.txt"
mk aide-gateonly; printf '1100. [gate]\n' > "$sk/aide-gateonly/workflow.txt"
mk aide-sub;     printf '1100. Load aide-a\n' > "$sk/aide-sub/workflow.txt"
mk aide-path;    printf '1100. Read aide-a/SKILL.md\n' > "$sk/aide-path/workflow.txt"
mk aide-wrongscale; printf '1110. A ten step in a level 1 skill\n' > "$sk/aide-wrongscale/workflow.txt"
mk aide-wrongscale-skill; printf '1300. A hundred step in a level 2 skill\n' > "$sk/aide-wrongscale-skill/workflow.txt"
mk aide-typo;    printf '1100. Parent\n' > "$sk/aide-typo/workflow.txt"
mk aide-typo-skill; printf '1250. Under 1200, which is not there\n' > "$sk/aide-typo-skill/workflow.txt"

expect 'good file passes' 0 'workflow-lint: 0 FAIL' aide-a
expect 'steps in the gap of a parent step pass' 0 'workflow-lint: 0 FAIL' aide-a-skill
expect 'level 3 steps pass' 0 'workflow-lint: 0 FAIL' aide-a-skill-b
expect 'top passes' 0 'workflow-lint: 0 FAIL' top
expect 'skill with no workflow adds nothing' 0 'workflow-lint: 0 FAIL' aide-nofile
expect 'flat file is INFO' 0 'INFO  aide-flat flat' aide-flat
expect 'title line' 1 'line 1 is not' aide-title
expect 'comment line' 1 'line 2 is not' aide-comment
expect 'blank line' 1 'line 2 is not' aide-blank
expect 'old step 1 in a skill' 1 'gap:' aide-plain
expect 'decimal number' 1 'line 1 is not' aide-decimal
expect 'step after the last top step' 1 'follows the last step' aide-late
expect 'step with no parent step' 1 'parent:' aide-early
expect 'numbers fall' 1 'order:' aide-unordered
expect 'number twice' 1 'twice' aide-twice
expect 'leading zero' 1 'leading zero' aide-zero
expect 'a top number in a skill' 1 'gap:' aide-topnum
expect 'ten step in a level 1 skill' 1 'gap:' aide-wrongscale
expect 'hundred step in a level 2 skill' 1 'gap:' aide-wrongscale-skill
expect 'typo puts a step under a missing parent' 1 'needs its parent step 1200' aide-typo-skill
expect 'gate not last' 1 'gate:' aide-gatemid
expect 'gate without text' 1 'gate:' aide-gateonly
expect 'load of a skill' 1 'D112' aide-sub
expect 'read of a file path is no call' 0 'workflow-lint: 0 FAIL' aide-path
expect 'number used above in the chain' 1 'used by a workflow above' aide-a-skill-b-c
expect 'no such skill' 2 '' aide-nothing
expect 'bad option' 2 'unknown option' --bogus
expect 'path in name' 2 'bad name' ../x

# A top file that is not the four steps fails.
printf '1000. A\n2000. B\n3000. C\n' > "$sk/workflow.txt"
expect 'top with three steps' 1 'top:' top
printf '1000. A\n2000. B\n3000. C\n4000. D\n' > "$sk/workflow.txt"
expect 'top without gate on step 4' 1 'top:' top
top

out=$(sh "$lint" --root "$root" --all 2>&1) && rc=0 || rc=$?
if [ "$rc" -eq 1 ] && printf '%s' "$out" | grep -q 'aide-twice'; then printf 'ok    --all reports a bad file\n'
else printf 'FAIL  --all reports a bad file (rc=%s)\n' "$rc"; failed=$((failed + 1)); fi
if printf '%s' "$out" | grep -q 'MISSING'; then printf 'FAIL  --all lists missing files\n'; failed=$((failed + 1)); fi
[ ! -f "$sk/aide-nofile/workflow.txt" ] || { printf 'FAIL  --all created a file\n'; failed=$((failed + 1)); }
[ "$failed" -eq 0 ]
