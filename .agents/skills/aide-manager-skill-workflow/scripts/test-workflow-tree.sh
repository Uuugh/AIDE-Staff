#!/bin/sh
# test-workflow-tree.sh - test workflow-tree.sh and workflow-chain.sh in a scratch office.
# Shell: POSIX sh. Needs: mktemp, mkdir, printf, rm, grep, cmp, cp, seq.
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
# run LABEL WANT-EXIT WANT-TEXT ARGS: run workflow-tree.sh and check its exit code and output.
run() {
  label=$1; want=$2; text=$3; shift 3
  out=$(sh "$tree" --root "$root" "$@" 2>&1) && rc=0 || rc=$?
  if [ "$rc" -ne "$want" ] || { [ -n "$text" ] && ! printf '%s' "$out" | grep -q -- "$text"; }; then
    printf 'FAIL  %s (rc=%s)\n%s\n' "$label" "$rc" "$out"; failed=$((failed + 1))
  else ok "$label"; fi
}
# has: check that a file holds the text.
has() { if grep -qF -- "$3" "$sk/$2"; then ok "$1"; else no "$1 ($2 lacks: $3)"; fi; }
# hasnot: check that a file does not hold the text.
hasnot() { if grep -qF -- "$3" "$sk/$2"; then no "$1 ($2 still has: $3)"; else ok "$1"; fi; }
# same: check that the scratch tree is as it was in the snapshot.
same() { if [ "$(snap)" = "$before" ]; then ok "$1"; else no "$1 (a file changed)"; fi; }
# fresh: a new scratch tree.
fresh() {
  rm -rf "$sk"; mkdir -p "$sk"
  printf '1000. Restate\n2000. Do the work\n3000. Check\n4000. Return [gate]\n' > "$sk/workflow.txt"
  mk aide-a; printf '1100. Plan, as step 1000 says\n1200. Do it after step 1120 and step 1100\n2100. Build\n' > "$sk/aide-a/workflow.txt"
  mk aide-a-skill; printf '1110. Under the plan\n1120. Next, after step 1110\n1210. Under the doing, see step 2100\n' > "$sk/aide-a-skill/workflow.txt"
  mk aide-a-skill-b; printf '1111. Deep step\n1121. Deeper, after step 1120\n' > "$sk/aide-a-skill-b/workflow.txt"
  mk aide-other; printf '1300. Other step of step 1000\n3100. First\n3200. Second, after step 3100\n' > "$sk/aide-other/workflow.txt"
  mk aide-flat; printf 'Workflow of aide-flat. Source: x.\n1. Flat\n' > "$sk/aide-flat/workflow.txt"
  mk aide-none
}
# snap: print every workflow file of the scratch tree, to compare before and after.
snap() { (cd "$sk" && cat workflow.txt ./*/workflow.txt); }
# lint_ok: the lint passes for each given skill.
lint_ok() {
  label=$1; shift
  for n in "$@"; do
    sh "$lint" --root "$root" "$n" >/dev/null 2>&1 || { no "$label ($n)"; return 0; }
  done
  ok "$label"
}

# The chain lookup reads the real folders.
fresh
run 'chain of a level 3 skill' 0 'aide-a-skill/workflow.txt' chain aide-a-skill-b
out=$(sh "$tree" --root "$root" chain aide-a-skill-b)
if [ "$(printf '%s\n' "$out" | wc -l | tr -d ' ')" -eq 4 ]; then ok 'chain lists top and three files'; else no 'chain lists four files'; fi
run 'skill with no workflow follows its parents' 0 'workflow.txt' chain aide-none
out=$(sh "$tree" --root "$root" show aide-a-skill-b | cut -f1 | tr '\n' ' ')
if [ "$out" = '1000 1100 1110 1111 1120 1121 1200 1210 2000 2100 3000 4000 ' ]; then ok 'show orders by number'; else no "show order: $out"; fi
out=$(sh "$tree" --root "$root" show aide-a-skill-b | sed -n '4p' | cut -f1,2)
if [ "$out" = "$(printf '1111\taide-a-skill-b')" ]; then ok 'show names the owner'; else no "show owner: $out"; fi
fresh; mkdir -p "$sk/aide-q" "$sk/aide-q-skill-r"; printf -- '---\nname: x\n---\n' > "$sk/aide-q-skill-r/SKILL.md"
run 'a parent folder that does not exist is skipped' 0 'workflow.txt' chain aide-q-skill-r

# insert: the number is the step plus one step of the level; a free number needs no shift.
fresh; before=$(snap)
run 'insert dry run' 0 'dry run' insert aide-a --after 2100 --text 'New last step'
same 'insert dry run changes nothing'
run 'level 1 insert takes the next hundred' 0 'new step 2200' insert aide-a --after 2100 --text 'New last step' --apply
has 'step 2200 is written' aide-a/workflow.txt '2200. New last step'
run 'level 2 insert right after a level 1 step' 0 'new step 2110' insert aide-a-skill --after 2100 --text 'First child' --apply
has 'step 2110 is written' aide-a-skill/workflow.txt '2110. First child'
run 'level 3 insert takes the next number' 0 'new step 1211' insert aide-a-skill-b --after 1210 --text 'Next' --apply
has 'step 1211 is written' aide-a-skill-b/workflow.txt '1211. Next'
lint_ok 'lint passes after the inserts' aide-a aide-a-skill aide-a-skill-b

# insert when the number is used: every changed number is listed, sub steps move with their parent.
fresh
run 'insert where the number is used' 0 'changed number: 1110 -> 1120' insert aide-a-skill --after 1100 --text 'Squeezed in'
fresh
run 'the sub step moves too' 0 'changed number: 1111 -> 1121' insert aide-a-skill --after 1100 --text 'Squeezed in' --apply
has 'new step 1110' aide-a-skill/workflow.txt '1110. Squeezed in'
has 'old 1110 is 1120' aide-a-skill/workflow.txt '1120. Under the plan'
has 'old 1120 is 1130' aide-a-skill/workflow.txt '1130. Next, after step 1120'
has 'sub step of 1110 is 1121' aide-a-skill-b/workflow.txt '1121. Deep step'
has 'sub step of 1120 is 1131' aide-a-skill-b/workflow.txt '1131. Deeper, after step 1130'
has 'reference to step 1120 follows (1130)' aide-a/workflow.txt 'after step 1130 and step 1100'
has 'reference to step 1100 stays' aide-a/workflow.txt 'and step 1100'
has 'top is not changed' workflow.txt '1000. Restate'
lint_ok 'lint passes after the shift' aide-a aide-a-skill aide-a-skill-b
fresh
run 'level 3 insert where the number is used' 0 'changed number: 1111 -> 1112' insert aide-a-skill-b --after 1110 --text 'First of the sub steps' --apply
has 'new step 1111' aide-a-skill-b/workflow.txt '1111. First of the sub steps'
has 'old 1111 is 1112' aide-a-skill-b/workflow.txt '1112. Deep step'

# insert refusals.
fresh; before=$(snap)
run 'insert into the top is refused' 1 'top file is fixed' insert top --after 1000 --text x
run 'insert after a step that is not in the chain' 1 'not in the chain' insert aide-a --after 7777 --text x
run 'insert without --after' 2 '--after' insert aide-a --text x
run 'insert without text' 2 '--text' insert aide-a --after 1000
run 'insert with a decimal step' 2 'whole' insert aide-a --after 1000.5 --text x
run 'insert in a flat file is refused' 1 'flat' insert aide-flat --after 1000 --text x
same 'the refusals changed nothing'
mk aide-f; printf '3300. First\n' > "$sk/aide-f/workflow.txt"
mk aide-f-skill; seq 3310 10 3390 | sed 's/$/. Step/' > "$sk/aide-f-skill/workflow.txt"
before=$(snap)
run 'a full gap is refused when a step shifts' 1 'gap of step 3300 is full' insert aide-f-skill --after 3300 --text x --apply
run 'a full gap is refused after its last step' 1 'gap of step 3300 is full' insert aide-f-skill --after 3390 --text x --apply
same 'the full gap changed nothing'

# renumber: the step moves with its sub steps.
fresh; before=$(snap)
run 'renumber dry run' 0 'dry run' renumber aide-a 2100 2200
same 'renumber dry run changes nothing'
run 'renumber aide-a 2100 2200 --apply' 0 'changed' renumber aide-a 2100 2200 --apply
has 'step 2200 is written' aide-a/workflow.txt '2200. Build'
hasnot 'step 2100 is gone' aide-a/workflow.txt '2100. Build'
has 'reference follows in a skill below' aide-a-skill/workflow.txt 'see step 2200'
fresh
run 'renumber moves the sub steps' 0 'changed number: 1210 -> 1910' renumber aide-a 1200 1900 --apply
has 'step 1900 is written' aide-a/workflow.txt '1900. Do it'
has 'sub step 1910 is written' aide-a-skill/workflow.txt '1910. Under the doing'
lint_ok 'lint passes after the renumber' aide-a aide-a-skill aide-a-skill-b
fresh; before=$(snap)
run 'renumber onto a used number' 1 'in use' renumber aide-a 1200 1100
run 'renumber a step that is not there' 1 'no step' renumber aide-a 7777 7778
run 'renumber to another parent' 1 'another parent' renumber aide-a 1200 2200
run 'renumber to a number of another level' 1 'not a number of the level' renumber aide-a 1200 1250
run 'renumber that passes another step' 1 'would pass step 1200' renumber aide-a 1100 1300
run 'renumber with a decimal' 2 'whole' renumber aide-a 1100 1100.5
run 'renumber the top' 1 'top file is fixed' renumber top 1000 1500
same 'a refused renumber changes nothing'

# remove: sub steps and references are reported; a clean remove changes the file.
fresh; before=$(snap)
run 'remove reports the sub steps' 1 'SUB step 1110 in aide-a-skill' remove aide-a 1100 --apply
run 'remove reports a sub step two levels below' 1 'SUB step 1111 in aide-a-skill-b' remove aide-a 1100
run 'remove reports the references' 1 'REF step 1100' remove aide-a 1100
same 'a refused remove changes nothing'
run 'remove a step that is not there' 1 'no step' remove aide-a 7777
run 'remove step still referenced' 1 'REF step 2100' remove aide-a 2100
printf '1100. Plan\n1200. Do it\n2100. Build\n' > "$sk/aide-a/workflow.txt"; printf '1110. Under\n' > "$sk/aide-a-skill/workflow.txt"; rm -rf "$sk/aide-a-skill-b"
before=$(snap)
run 'remove dry run' 0 'dry run' remove aide-a 2100
same 'remove dry run changes nothing'
run 'remove with no use left' 0 'changed' remove aide-a 2100 --apply
hasnot 'removed step is gone' aide-a/workflow.txt '2100. Build'
has 'the other steps keep their numbers' aide-a/workflow.txt '1200. Do it'

# usage errors.
run 'unknown command' 2 'unknown command' bogus
run 'missing argument' 2 'renumber NAME' renumber top 2
run 'unknown option' 2 'unknown option' --bogus chain top
run 'path in a name' 2 'bad name' chain ../x
run 'unknown skill' 2 'no such skill' chain aide-nothing
[ "$failed" -eq 0 ]
