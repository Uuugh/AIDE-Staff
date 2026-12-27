#!/bin/sh
# review.sh - mechanical part of a review: run the linter, map each line to a verdict by requirement id.
# Shell: POSIX sh. Needs: awk, sed, sh. Never writes a file.
set -eu

HERE=$(cd -- "$(dirname -- "$0")" && pwd)
LINT=$HERE/../../aide-core-skill-lint/scripts/lint.sh
REQ=$HERE/../../aide-requirements/scripts/requirements.sh

usage() {
  cat <<'EOF'
Usage: review.sh [--root DIR] [--verbose] TARGET...
Runs lint.sh on each TARGET (file, folder, or a skill or agent name) and prints one line per finding:
  FAIL ID path: evidence      a check failed
  PASS ID path                a check passed (with --verbose)
  FAIL ID path: line N: name  a function or class has no comment (one line per miss)
  JUDGE ID: rule text         no check exists; the reviewer judges it by hand
  JUDGE ID path: line N: text a check flags this line; the reviewer judges it (not a fail)
  NOCHECK path                nothing was checked; never report a pass
Last line: result=fail|incomplete|judge|pass fail=N pass=N judge=N nocheck=N
The script never changes a file (it has no dry-run: each run is read-only).
result=judge: no FAIL, but JUDGE lines are still open, so it is not a pass yet.
Exit: 0 no FAIL and no NOCHECK (JUDGE lines may remain), 1 FAIL, NOCHECK or runtime problem, 2 usage error.
EOF
}

ROOT=
VERBOSE=
while [ $# -gt 0 ]; do
  case $1 in
    --help | -h) usage; exit 0 ;;
    --root) [ $# -ge 2 ] || { echo "review: --root needs a folder" >&2; exit 2; }
      ROOT=$2; shift 2 ;;
    --verbose) VERBOSE=--verbose; shift ;;
    --) shift; break ;;
    -*) echo "review: unknown option $1" >&2; usage >&2; exit 2 ;;
    *) break ;;
  esac
done
[ $# -ge 1 ] || { echo "review: give at least one TARGET" >&2; usage >&2; exit 2; }
[ -z "$ROOT" ] || [ -d "$ROOT" ] || { echo "review: no such folder: $ROOT" >&2; exit 2; }
if [ ! -f "$LINT" ] || [ ! -f "$REQ" ]; then echo "review: linter or requirements.sh not found" >&2; exit 1; fi

nfail=0 npass=0 njudge=0 nnocheck=0 tools=
HERE_ROOT=$(cd "$(dirname "$0")/../../../.." && pwd)
for t in "$@"; do
  # A bare name (aide-help) is a skill folder or an agent file of this staff.
  case $t in
    */*) ;;
    *) if [ ! -e "$t" ]; then
         for c in "$HERE_ROOT/.agents/skills/$t" "$HERE_ROOT/.agents/agents/$t.md"; do
           if [ -e "$c" ]; then t=$c; break; fi
         done
       fi ;;
  esac
  if [ ! -e "$t" ] && { [ -z "$ROOT" ] || [ ! -e "$ROOT/$t" ]; }; then
    echo "NOCHECK $t: no such file or folder"
    nnocheck=$((nnocheck + 1))
    continue
  fi
  # shellcheck disable=SC2086 # ROOT and VERBOSE are empty or one word
  out=$(sh "$LINT" ${ROOT:+--root "$ROOT"} $VERBOSE "$t" 2>&1) || true
  while IFS= read -r line; do
    case $line in
      "FAIL R256 "*)
        # One FAIL per missing comment: the check joins its misses with "; ".
        head=${line%%: missing comment: *}; rest=${line#*: missing comment: }
        if [ "$rest" = "$line" ]; then echo "$line"; nfail=$((nfail + 1)); else
          while [ -n "$rest" ]; do
            one=${rest%%; *}
            echo "$head: $one"; nfail=$((nfail + 1))
            case $rest in *"; "*) rest=${rest#*; } ;; *) rest= ;; esac
          done
        fi
        tools=1 ;;
      "FAIL "*) echo "$line"; nfail=$((nfail + 1)) ;;
      "PASS "*) echo "$line"; npass=$((npass + 1)) ;;
      "NOCHECK "*) echo "$line"; nnocheck=$((nnocheck + 1)) ;;
      "REVIEW "*)
        rest=${line#REVIEW }
        case $rest in
          # A line with evidence (REVIEW ID path: line N: text) comes from a check.
          *": "*) echo "JUDGE $rest"; njudge=$((njudge + 1)) ;;
          *)
            for id in $rest; do
              text=$(sh "$REQ" show "$id" 2>/dev/null | sed -n 's/^text: *//p' | cut -c1-160)
              echo "JUDGE $id: ${text:-(rule text not found)}"
              njudge=$((njudge + 1))
            done ;;
        esac ;;
      checked=*) : ;;
      "") : ;;
      *) echo "NOTE $line" ;;
    esac
  done <<EOF
$out
EOF
done
# A tool file was checked: the checks cover functions and classes only.
case $tools in 1) echo "NOTE blocks inside functions are judged by the reader (R256)" ;; esac
if [ "$nfail" -gt 0 ]; then res=fail; elif [ "$nnocheck" -gt 0 ]; then res=incomplete; elif [ "$njudge" -gt 0 ]; then res=judge; else res=pass; fi
echo "result=$res fail=$nfail pass=$npass judge=$njudge nocheck=$nnocheck"
[ "$nfail" -eq 0 ] && [ "$nnocheck" -eq 0 ]
