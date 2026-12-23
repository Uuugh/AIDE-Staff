#!/bin/sh
# file-failures.sh - file each review.sh FAIL line as one backlog job in staff.db.
set -eu
HERE=$(cd -- "$(dirname -- "$0")" && pwd)
ROOT=$(cd -- "$HERE/../../../.." && pwd)
JOB=${AIDE_JOB_PY:-$ROOT/.agents/skills/aide-core-skill-task/scripts/job.py}
DB=${AIDE_STAFF_DB:-/home/aide/.local/state/aide/staff.db}
REQ=$ROOT/.agents/skills/aide-requirements/scripts/requirements.sh
REVIEW=$HERE/review.sh

usage() {
  cat <<'USAGE'
Usage: file-failures.sh [--dry-run] [--stdin] TARGET...
       file-failures.sh --list
Files one backlog job per FAIL line of review.sh (run on each TARGET, or read from stdin
with --stdin). JUDGE and NOCHECK lines file nothing. A FAIL is skipped when an open job
(status backlog, waiting or running) has the same title "Review FAIL Rnn NAME".
  --dry-run  print what would be filed; create nothing
  --list     print the open review jobs (id, title, status) and a final count line
  --stdin    read review.sh output from stdin instead of running it
Environment: AIDE_JOB_PY (job.py path), AIDE_STAFF_DB (staff.db path, read only here).
Exit: 0 ok, 1 runtime problem, 2 usage error.
USAGE
}

die() { echo "file-failures.sh: $*" >&2; exit "${2:-1}"; }

dry=0 list=0 stdin=0
while [ $# -gt 0 ]; do
  case $1 in
    --help|-h) usage; exit 0 ;;
    --dry-run) dry=1 ;;
    --list) list=1 ;;
    --stdin) stdin=1 ;;
    --) shift; break ;;
    -*) usage >&2; die "unknown option $1" 2 ;;
    *) break ;;
  esac
  shift
done

# open_titles: print "id<TAB>title<TAB>status" of open review jobs, read only.
open_jobs() {
  [ -f "$DB" ] || die "no database at $DB"
  python3 -I - "$DB" <<'PY' || die "cannot read $DB"
import sqlite3, sys
c = sqlite3.connect('file:%s?mode=ro' % sys.argv[1], uri=True)
for i, t, s in c.execute("SELECT job_id, title, status FROM jobs WHERE title LIKE 'Review FAIL %' "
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
: >"$T/seen"
filed=0 skipped=0
grep '^FAIL R[0-9][0-9]* ' "$T/review" >"$T/fails" || true
while IFS= read -r l; do
  rest=${l#FAIL }
  id=${rest%% *}
  path=${rest#* }
  path=${path%%: *}
  name=$(basename -- "$path")
  case $name in SKILL.md|workflow.txt) name=$(basename -- "$(dirname -- "$path")") ;; esac
  title="Review FAIL $id $name"
  if cut -f2 "$T/open" "$T/seen" | grep -qxF -- "$title"; then
    echo "skip: $title (open job exists)"; skipped=$((skipped + 1)); continue
  fi
  rule=$(sh "$REQ" show "$id" 2>/dev/null | sed -n 's/^text:  *//p') || rule=
  text="$l
Requirement $id: $rule
Fix it, then run review.sh on the same path; the FAIL must be gone."
  if [ "$dry" -eq 1 ]; then
    echo "would file: $title"
  else
    r=$(python3 -I "$JOB" dispatch --status backlog --agent aide-manager --skill aide-manager-skill-build-skill \
      --type code --difficulty 1 --title "$title" --assignment "$text") || die "job.py dispatch failed for $title"
    echo "filed: $title ($(printf '%s\n' "$r" | sed -n 's/^job: //p'))"
  fi
  printf '0\t%s\tseen\n' "$title" >>"$T/seen"
  filed=$((filed + 1))
done <"$T/fails"
echo "filed=$filed skipped=$skipped dry_run=$dry"
