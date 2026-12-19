#!/bin/sh
# review-all.sh - the audit: review.sh over every AIDE skill and agent file, then a table of findings by rule id.
# Shell: POSIX sh. Needs: sh, awk, sed, sort, find. Writes a file only with --out.
set -eu

HERE=$(cd -- "$(dirname -- "$0")" && pwd)
REVIEW=$HERE/review.sh
REQ=$HERE/../../aide-requirements/scripts/requirements.sh
ROOT=$(cd -- "$HERE/../../../.." && pwd)
OUT=

usage() {
  cat <<'EOF'
Usage: review-all.sh [--root DIR] [--out FILE]
Runs review.sh on every skill folder (aide-*) and agent file (aide-*.md, no handoff) of DIR.
Prints a table: each rule id with its FAIL count and its REVIEW count (lines a check flags for a reader).
Judgement-only rules are counted in one line, not listed. --out FILE also writes the output to FILE.
Last line: the review.sh result line. Exit: 0 no FAIL and no NOCHECK, 1 otherwise, 2 usage error.
EOF
}

while [ $# -gt 0 ]; do
  case $1 in
    --help | -h) usage; exit 0 ;;
    --root) [ $# -ge 2 ] || { echo "review-all: --root needs a folder" >&2; exit 2; }; ROOT=$2; shift 2 ;;
    --out) [ $# -ge 2 ] || { echo "review-all: --out needs a file" >&2; exit 2; }; OUT=$2; shift 2 ;;
    *) echo "review-all: unknown argument $1" >&2; usage >&2; exit 2 ;;
  esac
done
[ -d "$ROOT/.agents/skills" ] || { echo "review-all: no skills in $ROOT" >&2; exit 2; }

targets=$(cd "$ROOT" && { find .agents/skills -mindepth 1 -maxdepth 1 -type d -name 'aide-*' 2>/dev/null; find .agents/agents -maxdepth 1 -type f -name 'aide-*.md' ! -name '*-handoff.md' 2>/dev/null; } | sort)
# shellcheck disable=SC2086 # the targets are relative paths without spaces, one per line
res=$(sh "$REVIEW" --root "$ROOT" $targets 2>&1) || true

# One row per rule id: id, FAIL count, REVIEW count. A REVIEW line with evidence has a colon after its path.
rows=$(printf '%s\n' "$res" | awk -F'\t' '
  $1 ~ /^FAIL / { split($0, a, " "); f[a[2]]++ }
  /^JUDGE / { split($0, a, " "); if (a[2] ~ /:$/) jo++; else r[a[2]]++ }
  END {
    for (i in f) ids[i] = 1
    for (i in r) ids[i] = 1
    for (i in ids) printf "%s\t%d\t%d\n", i, f[i] + 0, r[i] + 0
    printf "JUDGEMENT\t%d\n", jo + 0
  }' | sort -k1.2n)
judge=$(printf '%s\n' "$rows" | awk -F'\t' '$1 == "JUDGEMENT" { print $2 }')
summary=$(printf '%s\n' "$res" | sed -n '$p')

rule_text() { sh "$REQ" show "$1" 2>/dev/null | sed -n 's/^text: *//p' | cut -c1-90; }
TAB=$(printf '\t')
table=$(printf '%s\n' "$rows" | while IFS="$TAB" read -r id nf nr; do
  [ "$id" = JUDGEMENT ] && continue
  printf '| %s | %s | %s | %s |\n' "$id" "$nf" "$nr" "$(rule_text "$id")"
done)
evidence=$(printf '%s\n' "$res" | awk '/^FAIL / || ($1 == "JUDGE" && $2 !~ /:$/)')
out=$(printf '| id | FAIL | REVIEW | rule |\n|---|---|---|---|\n%s\n\nJudgement lines read by hand (not listed per id): %s\n\nEvidence:\n%s\n%s\n' "$table" "$judge" "$evidence" "$summary")
printf '%s\n' "$out"
if [ -n "$OUT" ]; then
  mkdir -p "$(dirname -- "$OUT")"
  printf '%s\n' "$out" > "$OUT"
fi
case $summary in *"fail=0 "*"nocheck=0"*) exit 0 ;; *) exit 1 ;; esac
