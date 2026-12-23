#!/bin/sh
# review-all.sh - the audit: review.sh over every AIDE skill and agent file, then a table of findings by rule id.
# Shell: POSIX sh. Needs: sh, awk, sed, sort, find, git. Writes a file only with --out, or with --full (R249).
set -eu

HERE=$(cd -- "$(dirname -- "$0")" && pwd)
REVIEW=$HERE/review.sh
REQ=$HERE/../../aide-requirements/scripts/requirements.sh
ROOT=$(cd -- "$HERE/../../../.." && pwd)
OUT=
FULL=0 STALE=0 DRY=0
OFFICE=${AIDE_OFFICE_DIR:-/home/aide/projects/AIDE-Office}
STATE=${AIDE_STATE_DIR:-/home/aide/.local/state/aide}
FILER=$HERE/file-failures.sh

usage() {
  cat <<'EOF'
Usage: review-all.sh [--root DIR] [--out FILE]
Runs review.sh on every skill folder (aide-*) and agent file (aide-*.md, no handoff) of DIR.
Prints a table: each rule id with its FAIL count and its REVIEW count (lines a check flags for a reader).
Judgement-only rules are counted in one line, not listed. --out FILE also writes the output to FILE.
Last line: the review.sh result line. Exit: 0 no FAIL and no NOCHECK, 1 otherwise, 2 usage error.
Usage: review-all.sh --full [--root DIR] [--office DIR] [--state DIR] [--dry-run]
Full review (R249): the same procedure for DIR (AIDE-Staff) and for the office folder: review.sh over every
aide-* skill and agent and every other tracked file ("git ls-files") (office default $AIDE_OFFICE_DIR or /home/aide/projects/AIDE-Office).
Writes STATE/reviews/full-review-DATE.md (counts per repo, files with NOCHECK = never reviewed),
files ONE backlog job per report through file-failures.sh, and records the time in STATE/last_full_review.
STATE defaults to $AIDE_STATE_DIR or /home/aide/.local/state/aide. --dry-run files nothing and writes nothing.
Exit: 0 the review ran, 1 runtime problem, 2 usage error.
Usage: review-all.sh --stale [--state DIR]
Prints STALE and exits 1 when the last full review is older than 24 hours or missing; else prints fresh and exits 0.
EOF
}

while [ $# -gt 0 ]; do
  case $1 in
    --help | -h) usage; exit 0 ;;
    --root) [ $# -ge 2 ] || { echo "review-all: --root needs a folder" >&2; exit 2; }; ROOT=$2; shift 2 ;;
    --out) [ $# -ge 2 ] || { echo "review-all: --out needs a file" >&2; exit 2; }; OUT=$2; shift 2 ;;
    --full) FULL=1; shift ;;
    --stale) STALE=1; shift ;;
    --dry-run) DRY=1; shift ;;
    --office) [ $# -ge 2 ] || { echo "review-all: --office needs a folder" >&2; exit 2; }; OFFICE=$2; shift 2 ;;
    --state) [ $# -ge 2 ] || { echo "review-all: --state needs a folder" >&2; exit 2; }; STATE=$2; shift 2 ;;
    *) echo "review-all: unknown argument $1" >&2; usage >&2; exit 2 ;;
  esac
done
if [ "$STALE" -eq 1 ]; then
  [ "$FULL" -eq 0 ] || { echo "review-all: --stale and --full exclude each other" >&2; exit 2; }
  last=$(cat "$STATE/last_full_review" 2>/dev/null || true)
  case $last in '' | *[!0-9]*) echo "STALE: no full review recorded"; exit 1 ;; esac
  age=$(( ${AIDE_NOW:-$(date +%s)} - last ))
  if [ "$age" -gt 86400 ]; then echo "STALE: last full review $((age / 3600)) hours ago"; exit 1; fi
  echo "fresh: last full review $((age / 3600)) hours ago"; exit 0
fi
[ "$DRY" -eq 0 ] || [ "$FULL" -eq 1 ] || { echo "review-all: --dry-run needs --full" >&2; exit 2; }
[ -d "$ROOT/.agents/skills" ] || { echo "review-all: no skills in $ROOT" >&2; exit 2; }

if [ "$FULL" -eq 1 ]; then
  REVIEW=${AIDE_REVIEW_SH:-$REVIEW}
  # One procedure for each repo (D123): the aide-* skills and agents, and every other tracked file.
  repo_targets() {
    { git -C "$1" ls-files | grep -v '^\.agents/skills/\|^\.agents/agents/'
      git -C "$1" ls-files .agents/skills .agents/agents | awk -F/ '
        $2 == "skills" && $3 ~ /^aide-/ && NF > 3 { print $1 "/" $2 "/" $3 }
        $2 == "agents" && $3 ~ /^aide-.*\.md$/ && $3 !~ /-handoff\.md$/ && NF == 3 { print }' | sort -u; } | sort
  }
  repo_review() { # DIR LABEL: writes $T/LABEL.t (targets) and $T/LABEL.r (review.sh output)
    git -C "$1" rev-parse --git-dir >/dev/null 2>&1 || { echo "review-all: $1 is not a git repository" >&2; exit 1; }
    repo_targets "$1" >"$T/$2.t"
    # shellcheck disable=SC2046 # the targets are paths without spaces, one per line
    (cd "$1" && sh "$REVIEW" --root "$1" $(cat "$T/$2.t")) >"$T/$2.r" 2>&1 || true
  }
  T=$(mktemp -d); trap 'rm -rf "$T"' EXIT INT TERM
  repo_review "$ROOT" staff
  repo_review "$OFFICE" office
  cat "$T/staff.r" "$T/office.r" >"$T/all.r"
  day=$(date +%F)
  {
    echo "# Full review $day"
    echo
    echo "- AIDE-Staff ($(wc -l <"$T/staff.t" | tr -d ' ') targets): $(sed -n '$p' "$T/staff.r")"
    echo "- AIDE-Office ($(wc -l <"$T/office.t" | tr -d ' ') targets): $(sed -n '$p' "$T/office.r")"
    echo
    echo "## Not reviewed (NOCHECK: nothing checks these; never a pass)"
    grep '^NOCHECK ' "$T/all.r" | sed 's/^NOCHECK /- /' || true
    echo
    echo "## FAIL"
    grep '^FAIL ' "$T/all.r" || echo "none"
  } >"$T/report"
  cat "$T/report"
  if [ "$DRY" -eq 1 ]; then
    sh "$FILER" --dry-run --report "$STATE/reviews/full-review-$day.md" --stdin <"$T/all.r"
    echo "dry run: no report file, no job, no timestamp written"
    exit 0
  fi
  mkdir -p "$STATE/reviews"
  cp "$T/report" "$STATE/reviews/full-review-$day.md"
  sh "$FILER" --report "$STATE/reviews/full-review-$day.md" --stdin <"$T/all.r"
  date +%s >"$STATE/last_full_review"
  echo "report: $STATE/reviews/full-review-$day.md"
  exit 0
fi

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
