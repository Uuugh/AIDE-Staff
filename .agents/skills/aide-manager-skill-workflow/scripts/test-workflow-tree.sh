#!/bin/sh
# test-workflow-tree.sh - test workflow-tree.sh and workflow-chain.sh in a scratch office.
# Shell: POSIX sh. Needs: mktemp, mkdir, printf, rm, grep, cmp, cp.
set -eu
here=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
tree=$here/workflow-tree.sh
lint=$here/workflow-lint.sh
root=$(mktemp -d)
trap 'rm -rf "$root"' EXIT HUP INT TERM
sk=$root/.agents/skills
failed=0

# mk: make a skill folder with a SKILL.md in the scratch tree.
mk() { mkdir -p "$sk/$1"; printf -- '---\nname: %s\n---\n' "$1" > "$sk/$1/SKILL.md"; }
# ok: print one passing test line.
ok() { printf 'ok    %s\n' "$1"; }
# no: print one failing test line and count it.
no() { printf 'FAIL  %s\n' "$1"; failed=$((failed + 1)); }
# run LABEL WANT-EXIT WANT-TEXT ARGS...: run workflow-tree.sh and check its exit code and output.
run() {
  label=$1; want=$2; text=$3; shift 3
  out=$(sh "$tree" --root "$root" "$@" 2>&1) && rc=0 || rc=$?
  if [ "$rc" -ne "$want" ] || { [ -n "$text" ] && ! printf '%s' "$out" | grep -q -- "$text"; }; then
    printf 'FAIL  %s (rc=%s)\n%s\n' "$label" "$rc" "$out"; failed=$((failed + 1))
  else ok "$label"; fi
}
# has LABEL FILE TEXT: the file holds the text as a fixed line part.
has() { if grep -qF -- "$3" "$sk/$2"; then ok "$1"; else no "$1 ($2 lacks: $3)"; fi; }
# hasnot: check that a file does not hold the text.
hasnot() { if grep -qF -- "$3" "$sk/$2"; then no "$1 ($2 still has: $3)"; else ok "$1"; fi; }
fresh() { # a new scratch tree
  rm -rf "$sk"; mkdir -p "$sk"
  printf '1. Restate\n2. Do the work\n4. Return [gate]\n' > "$sk/workflow.txt"
  mk aide-a; printf '2.1. Plan, as step 2 says\n2.2. Do it after step 2.1\n' > "$sk/aide-a/workflow.txt"
  mk aide-a-skill; printf '2.1.1. Under the plan\n2.2.1. Under the doing\n2.3. See step 2.2 and step 12\n' > "$sk/aide-a-skill/workflow.txt"
  mk aide-a-skill-b; printf '2.1.1.1. Deep step\n4.1. After the return\n' > "$sk/aide-a-skill-b/workflow.txt"
  mk aide-other; printf '2.1. Other step of step 2\n4.2. First\n4.3. Second, after step 4.2\n' > "$sk/aide-other/workflow.txt"
  mk aide-flat; printf 'Workflow of aide-flat. Source: x.\n1. Flat\n' > "$sk/aide-flat/workflow.txt"
  mk aide-none
}
# snap: print every workflow file of the scratch tree, to compare before and after.
snap() { (cd "$sk" && cat workflow.txt ./*/workflow.txt); }

# The chain lookup reads the real folders.
fresh
run 'chain of a depth 3 skill' 0 'aide-a-skill/workflow.txt' chain aide-a-skill-b
out=$(sh "$tree" --root "$root" chain aide-a-skill-b); if [ "$(printf '%s\n' "$out" | wc -l | tr -d ' ')" -eq 4 ]; then ok 'chain lists top and three files'; else no 'chain lists four files'; fi
run 'skill with no workflow follows its parents' 0 'workflow.txt' chain aide-none
run 'show orders by number' 0 '2.1.1.1' show aide-a-skill-b
out=$(sh "$tree" --root "$root" show aide-a-skill-b | cut -f1 | tr '\n' ' ')
if [ "$out" = '1 2 2.1 2.1.1 2.1.1.1 2.2 2.2.1 2.3 4 4.1 ' ]; then ok 'show order 2 < 2.1 < 2.1.1.1 < 2.2 < 2.3 < 4'; else no "show order: $out"; fi
fresh; printf '1. A\n2. B\n10. C\n' > "$sk/workflow.txt"; mk aide-x; printf '2.9. N\n2.10. M\n' > "$sk/aide-x/workflow.txt"
out=$(sh "$tree" --root "$root" show aide-x | cut -f1 | tr '\n' ' ')
if [ "$out" = '1 2 2.9 2.10 10 ' ]; then ok 'numbers compare as numbers (2.9 < 2.10 < 10)'; else no "numeric order: $out"; fi
fresh; mkdir -p "$sk/aide-q" "$sk/aide-q-skill-r"; printf -- '---\nname: x\n---\n' > "$sk/aide-q-skill-r/SKILL.md"
run 'a parent folder that does not exist is skipped' 0 'workflow.txt' chain aide-q-skill-r

# renumber: 2 becomes 3 and every 2.x below it becomes 3.x.
fresh; before=$(snap)
run 'renumber dry run' 0 'dry run' renumber top 2 3
if [ "$(snap)" = "$before" ]; then ok 'dry run changes nothing'; else no 'dry run changed a file'; fi
run 'renumber top 2 3 --apply' 0 'changed' renumber top 2 3 --apply
has 'top step 3' workflow.txt '3. Do the work'
has 'child 3.1 in aide-a' aide-a/workflow.txt '3.1. Plan'
has 'child 3.2 in aide-a' aide-a/workflow.txt '3.2. Do it'
has 'grandchild 3.1.1' aide-a-skill/workflow.txt '3.1.1. Under the plan'
has 'great grandchild 3.1.1.1' aide-a-skill-b/workflow.txt '3.1.1.1. Deep step'
has 'other skill 3.1' aide-other/workflow.txt '3.1. Other step'
if grep -q '^2\.' "$sk/aide-a/workflow.txt"; then no 'a 2.x step is left in aide-a'; else ok 'no 2.x step left in aide-a'; fi
has 'text "step 2" becomes "step 3"' aide-a/workflow.txt 'as step 3 says'
has 'text "step 2.1" becomes "step 3.1"' aide-a/workflow.txt 'after step 3.1'
has 'step 12 is not touched' aide-a-skill/workflow.txt 'step 12'
has 'step 4.1 stays' aide-a-skill-b/workflow.txt '4.1. After the return'
lint_ok() { # label NAME...: the lint passes for each NAME (the fixture top has no step 3, so top itself is not linted)
  label=$1; shift
  for n in "$@"; do
    sh "$lint" --root "$root" "$n" >/dev/null 2>&1 || { no "$label ($n)"; return 0; }
  done
  ok "$label"
}
lint_ok 'lint passes after renumber' aide-a aide-a-skill aide-a-skill-b aide-other

# renumber refusals.
fresh; before=$(snap)
run 'renumber onto a used number' 1 'in use' renumber top 2 4
run 'renumber a step that is not there' 1 'no step' renumber aide-a 2.7 2.8
run 'renumber to another parent' 1 'same parent' renumber aide-a 2.1 3.1
run 'renumber that breaks the order' 1 'order' renumber aide-a 2.1 2.5 --apply
if [ "$(snap)" = "$before" ]; then ok 'a refused renumber changes nothing'; else no 'a refused renumber changed a file'; fi

# insert: the later siblings move up, children with them.
fresh
run 'insert dry run' 0 'dry run' insert aide-a 2.1 --text 'New first step'
fresh
run 'insert 2.1 in aide-a --apply' 0 'changed' insert aide-a 2.1 --text 'New first step' --apply
has 'new step 2.1' aide-a/workflow.txt '2.1. New first step'
has 'old 2.1 is 2.2' aide-a/workflow.txt '2.2. Plan'
has 'old 2.2 is 2.3' aide-a/workflow.txt '2.3. Do it'
has 'child follows its parent' aide-a-skill/workflow.txt '2.2.1. Under the plan'
has 'reference follows' aide-a/workflow.txt 'after step 2.2'
lint_ok 'lint passes after insert' aide-a aide-a-skill aide-a-skill-b aide-other
fresh
run 'insert with a missing parent' 1 'parent step' insert aide-a 5.1 --text x
run 'insert without text' 2 '--text' insert aide-a 2.1
run 'insert of a plain number below the top' 1 'top level' insert aide-a 7 --text x

# remove: orphans are reported; a clean remove closes the gap.
fresh; before=$(snap)
run 'remove with orphans is refused' 1 'ORPHAN step 2.1.1 in aide-a-skill' remove aide-a 2.1 --apply
run 'remove reports references' 1 'REF step 2.1' remove aide-a 2.1
if [ "$(snap)" = "$before" ]; then ok 'a refused remove changes nothing'; else no 'a refused remove changed a file'; fi
run 'remove a step that is not there' 1 'no step' remove aide-a 2.9
run 'remove a step that a reference names' 1 'REF step 4.2' remove aide-other 4.2 --apply
if [ "$(snap)" = "$before" ]; then ok 'a refused remove of a referenced step changes nothing'; else no 'a refused remove of a referenced step changed a file'; fi
printf '2.1. Other step of step 2\n4.2. First\n4.3. Second\n' > "$sk/aide-other/workflow.txt"
before=$(snap)
run 'remove dry run' 0 'dry run' remove aide-other 4.2
if [ "$(snap)" = "$before" ]; then ok 'remove dry run changes nothing'; else no 'remove dry run changed a file'; fi
run 'remove with no use left' 0 'changed' remove aide-other 4.2 --apply
has 'gap is closed' aide-other/workflow.txt '4.2. Second'
hasnot 'removed step is gone' aide-other/workflow.txt 'First'

# usage errors and a flat file.
run 'unknown command' 2 'unknown command' bogus
run 'bad number' 2 'step numbers' renumber top x y
run 'missing argument' 2 'renumber NAME' renumber top 2
run 'unknown option' 2 'unknown option' --bogus chain top
run 'path in a name' 2 'bad name' chain ../x
run 'unknown skill' 2 'no such skill' chain aide-nothing
fresh
run 'insert in a flat file is refused' 1 'flat' insert aide-flat 2.1 --text x
[ "$failed" -eq 0 ]
