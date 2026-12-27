#!/bin/sh
# shellcheck disable=SC2015 # "A && B || no" is the test idiom: no only reports a failure
# test-requirements.sh - bad and good input for requirements.sh, on a temporary state folder. POSIX sh.
set -eu
case ${1:-} in
  '') ;;
  -h | --help) echo "Usage: test-requirements.sh   Runs requirements.sh on fixtures in a temporary AIDE_STATE_DIR. Exit 0 pass, 1 fail."; exit 0 ;;
  *) echo "test-requirements.sh: takes no argument" >&2; exit 2 ;;
esac
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
R=$HERE/requirements.sh
D=$HERE/../../aide-assistant-skill-decisions/scripts/decisions.sh
src=$HERE/../requirements.tsv
t=$(mktemp -d)
trap 'rm -rf "$t"' EXIT
# The real staff.db is never touched: the table lives in a temporary folder.
AIDE_STATE_DIR=$t/state
export AIDE_STATE_DIR
bad=0
# ok LABEL: pass. no LABEL DETAIL: fail.
ok() { echo "ok   $1"; }
# Report a failed test and remember it.
no() { echo "FAIL $1: $2"; bad=1; }
# expect LABEL WANT_RC FILE: run check on the file only.
expect() {
  rc=0; out=$(sh "$R" check "$3" 2>&1) || rc=$?
  if [ "$rc" = "$2" ]; then ok "$1"; else no "$1" "rc=$rc, wanted $2: $out"; fi
}
head -1 "$src" > "$t/good.tsv"; sed -n 2p "$src" >> "$t/good.tsv"
expect "one good row" 0 "$t/good.tsv"
head -1 "$src" > "$t/orphan.tsv"; sed -n 2p "$src" | awk -F'\t' 'BEGIN{OFS="\t"} {$3=$3" see R999"; print}' >> "$t/orphan.tsv"
expect "reason names a rule that is not there" 1 "$t/orphan.tsv"
head -1 "$src" > "$t/dup.tsv"; sed -n 2p "$src" >> "$t/dup.tsv"; sed -n 2p "$src" >> "$t/dup.tsv"
expect "duplicate id" 1 "$t/dup.tsv"
head -1 "$src" > "$t/short.tsv"; sed -n 2p "$src" | cut -f1-3 >> "$t/short.tsv"
expect "malformed row" 1 "$t/short.tsv"

# The table: import the real export, read it back, change it, and see the export follow.
AIDE_REQUIREMENTS_FILE=$t/export.tsv
export AIDE_REQUIREMENTS_FILE
cp "$src" "$AIDE_REQUIREMENTS_FILE"
out=$(sh "$R" import) && ok "import: $out" || no import "$out"
out=$(sh "$R" import) && [ "$out" = "imported $(($(wc -l < "$src") - 1)) rules: 0 added, 0 updated, 0 removed" ] && ok "second import changes nothing" || no "second import" "$out"
sh "$R" export "$t/out.tsv" && cmp -s "$src" "$t/out.tsv" && ok "export equals the file in git" || no export "differs"
[ "$(sh "$R" check)" = "check: ok" ] && ok "check on the table" || no "check on the table" "not ok"
id=$(sh "$R" add --text "Test rule" --reason "Because." --applies-to skill --check lint/x-y)
[ "$id" = R$(($(wc -l < "$src"))) ] && ok "add gives the next number $id" || no add "$id"
tail -1 "$AIDE_REQUIREMENTS_FILE" | grep -q "^$id	Test rule	Because.	skill	active		lint/x-y$" && ok "add rewrites the export" || no "add export" "$(tail -1 "$AIDE_REQUIREMENTS_FILE")"
sh "$R" show "$id" | grep -q '^validate:   lint/x-y$' && ok "show" || no show "missing"
sh "$R" setcheck "$id" "" && sh "$R" show "$id" | grep -q '^validate:   $' && ok "setcheck clears" || no setcheck "not cleared"
printf '%s\n' "x" >> "$AIDE_REQUIREMENTS_FILE"
rc=0; sh "$R" check >/dev/null 2>&1 || rc=$?
[ "$rc" = 1 ] && ok "check finds an export that differs from the table" || no drift "rc=$rc"
rc=0; sh "$R" import >/dev/null 2>&1 || rc=$?
[ "$rc" = 1 ] && ok "import refuses a bad file" || no "bad import" "rc=$rc"
sh "$R" export && [ "$(sh "$R" check)" = "check: ok" ] && ok "export repairs it" || no repair "not ok"
rc=0; sh "$R" retire "$id" --decision D1 >/dev/null 2>&1 || rc=$?
[ "$rc" = 1 ] && ok "retire refuses a decision that is not in the table" || no retire "rc=$rc"
sh "$D" add --title T --decision D --why W >/dev/null
sh "$R" retire "$id" --decision D1 >/dev/null && sh "$R" list --all | grep -q "^$id \[skill\] (retired D1) Test rule$" && ok "retire after the decision exists" || no retire "failed"
rc=0; sh "$R" retire "$id" --decision D1 >/dev/null 2>&1 || rc=$?
[ "$rc" = 1 ] && ok "a retired rule cannot retire twice" || no retire2 "rc=$rc"
# From here the decisions table holds one row, so the old rules that name other decisions fail check; the rest is not checked.
out=$(sh "$R" retarget skill skill,agent --decision D1 2>&1) && echo "$out" | grep -q ' rules changed$' && ok "retarget: $out" || no retarget "$out"
exit "$bad"
