#!/bin/sh
# file-failures.sh - file one backlog job per review report that has FAIL lines (R249).
set -eu
HERE=$(cd -- "$(dirname -- "$0")" && pwd)
ROOT=$(cd -- "$HERE/../../../.." && pwd)
JOB=${AIDE_JOB_PY:-$ROOT/.agents/skills/aide-core-skill-run-job/scripts/run_job.py}
DB=${AIDE_STAFF_DB:-/home/aide/.local/state/aide/staff.db}
REVIEW=$HERE/review.sh

usage() {
  cat <<'USAGE'
Usage: file-failures.sh [--dry-run] [--report FILE] [--stdin] TARGET...
       file-failures.sh --list
Reads the review.sh output (run on each TARGET, or from stdin with --stdin). A run with any
FAIL files ONE job titled "Review report YYYY-MM-DD: N failures"; its assignment names the
report file and says: fix them, then re-run the review. With no FAIL nothing is filed. When an
open review report job (status backlog, waiting or running) exists, nothing is filed and its id
and the current count are printed. JUDGE and NOCHECK lines file nothing.
  --report FILE  the dated report that lists every FAIL line (default: the FAIL lines go in the job)
  --dry-run  print what would be filed; create nothing
  --list     print the open review report jobs (id, title, status) and a final count line
  --stdin    read review.sh output from stdin instead of running it
Environment: AIDE_JOB_PY (run_job.py path), AIDE_STAFF_DB (staff.db path, read only here).
Exit: 0 ok, 1 runtime problem, 2 usage error.
USAGE
}

die() { echo "file-failures.sh: $*" >&2; exit "${2:-1}"; }

dry=0 list=0 stdin=0 report=
while [ $# -gt 0 ]; do
  case $1 in
    --help|-h) usage; exit 0 ;;
    --dry-run) dry=1 ;;
    --list) list=1 ;;
    --stdin) stdin=1 ;;
    --report) [ $# -ge 2 ] || { usage >&2; die "--report needs a file" 2; }; report=$2; shift ;;
    --) shift; break ;;
    -*) usage >&2; die "unknown option $1" 2 ;;
    *) break ;;
  esac
  shift
done

# open_jobs: print "id<TAB>title<TAB>status" of open review jobs, read only.
open_jobs() {
  [ -f "$DB" ] || die "no database at $DB"
  python3 -I - "$DB" <<'PY' || die "cannot read $DB"
import sqlite3, sys
c = sqlite3.connect('file:%s?mode=ro' % sys.argv[1], uri=True)
for i, t, s in c.execute("SELECT job_id, title, status FROM jobs WHERE (title LIKE 'Review report %' OR title LIKE 'Review FAIL %') "
                         "AND status IN ('backlog','waiting','running') ORDER BY job_id"):
    print('%s\t%s\t%s' % (i, t.replace('\t', ' ').replace('\n', ' '), s))
PY
}

if [ "$list" -eq 1 ]; then
  if [ $# -ne 0 ] || [ "$dry" -ne 0 ] || [ "$stdin" -ne 0 ]; then usage >&2; die "--list takes no other argument" 2; fi
  out=$(open_jobs)
  n=0
  if [ -n "$out" ]; then
    printf '%s\n' "$out" | while IFS='	' read -r i t s; do printf '%s  %s  %s\n' "$i" "$t" "$s"; done
    n=$(printf '%s\n' "$out" | wc -l)
  fi
  echo "open review jobs: $n"
  exit 0
fi

if [ "$stdin" -eq 1 ]; then
  [ $# -eq 0 ] || { usage >&2; die "--stdin takes no TARGET" 2; }
else
  [ $# -gt 0 ] || { usage >&2; die "give a TARGET, --stdin or --list" 2; }
fi

T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT INT TERM
if [ "$stdin" -eq 1 ]; then
  cat >"$T/review"
else
  : >"$T/review"
  for t in "$@"; do sh "$REVIEW" "$t" >>"$T/review" 2>&1 || true; done
fi
open_jobs >"$T/open"
grep '^FAIL R[0-9][0-9]* ' "$T/review" >"$T/fails" || true
n=$(wc -l <"$T/fails" | tr -d ' ')
day=$(date +%F)
if [ "$n" -eq 0 ]; then echo "no FAIL: nothing filed"; echo "filed=0 skipped=0 dry_run=$dry"; exit 0; fi
cur=$(grep -m1 "	Review report .*	" "$T/open" || true)
if [ -n "$cur" ]; then
  id=${cur%%	*}
  echo "skip: open review report job $id (current failures: $n)"
  echo "filed=0 skipped=1 dry_run=$dry"; exit 0
fi
title="Review report $day: $n failures"
if [ -n "$report" ]; then
  where="The report $report lists every FAIL line."
else
  where="The FAIL lines:
$(cat "$T/fails")"
fi
text="$where
Fix them, then re-run the review (review-all.sh --full); the report must show no FAIL. Requirement R249: one backlog job per review report."
if [ "$dry" -eq 1 ]; then
  echo "would file: $title"
else
  r=$(python3 -I "$JOB" dispatch --status backlog --agent aide-manager --skill aide-manager-skill-build-skill \
    --type code --difficulty 1 --title "$title" --assignment "$text") || die "run_job.py dispatch failed for $title"
  echo "filed: $title ($(printf '%s\n' "$r" | sed -n 's/^job: //p'))"
fi
echo "filed=1 skipped=0 dry_run=$dry"
