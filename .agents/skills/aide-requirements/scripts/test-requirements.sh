#!/bin/sh
# test-requirements.sh - bad and good input for requirements.sh check. POSIX sh.
set -eu
case ${1:-} in
  '') ;;
  -h | --help) echo "Usage: test-requirements.sh   Runs requirements.sh check on bad and good fixtures. Exit 0 pass, 1 fail."; exit 0 ;;
  *) echo "test-requirements.sh: takes no argument" >&2; exit 2 ;;
esac
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
R=$HERE/requirements.sh
src=$HERE/../requirements.tsv
t=$(mktemp -d)
trap 'rm -rf "$t"' EXIT
bad=0
# expect LABEL WANT_RC FILE: run check on FILE.
expect() {
  rc=0; out=$(AIDE_REQUIREMENTS_FILE=$3 sh "$R" check 2>&1) || rc=$?
  if [ "$rc" = "$2" ]; then echo "ok   $1"; else echo "FAIL $1 (rc=$rc, wanted $2): $out"; bad=1; fi
}
head -1 "$src" > "$t/good.tsv"; sed -n 2p "$src" >> "$t/good.tsv"
expect "one good row" 0 "$t/good.tsv"
head -1 "$src" > "$t/orphan.tsv"; sed -n 2p "$src" | awk -F'\t' 'BEGIN{OFS="\t"} {$3=$3" see R999"; print}' >> "$t/orphan.tsv"
expect "reason names a rule that is not there" 1 "$t/orphan.tsv"
head -1 "$src" > "$t/dup.tsv"; sed -n 2p "$src" >> "$t/dup.tsv"; sed -n 2p "$src" >> "$t/dup.tsv"
expect "duplicate id" 1 "$t/dup.tsv"
head -1 "$src" > "$t/short.tsv"; sed -n 2p "$src" | cut -f1-3 >> "$t/short.tsv"
expect "malformed row" 1 "$t/short.tsv"
exit "$bad"
