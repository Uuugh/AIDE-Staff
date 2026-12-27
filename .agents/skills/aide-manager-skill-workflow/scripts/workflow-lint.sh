#!/bin/sh
# shellcheck disable=SC2154 # the aide_ variables come from paths.sh
# workflow-lint.sh - check the workflow.txt of AIDE skills (aide-manager-skill-workflow).
# Shell: POSIX sh. Needs: awk, grep, sed, ls.
set -eu
# shellcheck source=/dev/null
. "$(dirname -- "$0")/../../aide-core/scripts/paths.sh"

usage() {
  cat <<'EOF2'
Usage: workflow-lint.sh [--root DIR] NAME | --all
Checks .agents/skills/NAME/workflow.txt. NAME is aide-foo or the full folder name.
  FAIL R202: workflow.txt missing (with NAME only; --all lists these as MISSING).
  FAIL format: the first line is not "Workflow of NAME. Source: TEXT".
  FAIL format: a later line is not "N. text", or N is not 1, 2, 3 in order.
  FAIL gate: [gate] is not the last text of its line, or a step is only "[gate]".
  FAIL D112: a step starts with Load or Read and names an existing skill.
  INFO R197: the same step loads the parent skill of a manager level, which R197
        requires. R197 and D112 conflict; the user decides. Both are reported.
Blank lines and lines that start with # are ignored, as run_job.py ignores them.
--all lints each skill that has a workflow.txt and lists each skill without one.
Default DIR: the office root.
Exit: 0 no FAIL, 1 a FAIL, 2 usage error. MISSING in --all does not change the exit.
EOF2
}

usage_error() { printf 'workflow-lint.sh: %s\n' "$*" >&2; usage >&2; exit 2; }

fails=0
bad() { printf 'FAIL  %s\n' "$*"; fails=$((fails + 1)); }

lint_one() { # skills_dir name
  dir=$1/$2
  file=$dir/workflow.txt
  if [ ! -f "$file" ]; then
    bad "$2 R202: no workflow.txt"
    return 0
  fi
  first=$(sed -n '1p' "$file")
  case $first in
    "Workflow of $2. Source: "?*) ;;
    *) bad "$2 format: line 1 must be 'Workflow of $2. Source: TEXT'" ;;
  esac
  awk -v n="$2" '
    NR == 1 && $0 !~ /^[0-9]+\. / { next }
    /^[ \t]*$/ || /^[ \t]*#/ { next }
    {
      k++
      if ($0 !~ /^[0-9]+\. [^ ]/) { printf "FAIL  %s format: line %d is not \"N. text\"\n", n, NR; next }
      num = $0; sub(/\..*/, "", num)
      if (num + 0 != k) printf "FAIL  %s format: line %d has number %s, expected %d\n", n, NR, num, k
      body = $0; sub(/^[0-9]+\. /, "", body)
      if (body ~ /\[gate\]/ && body !~ /[^ ] \[gate\]$/) printf "FAIL  %s gate: line %d needs text, then [gate] last\n", n, NR
    }
  ' "$file" > "${TMPOUT:?}"
  if [ -s "$TMPOUT" ]; then
    cat "$TMPOUT"
    fails=$((fails + $(wc -l < "$TMPOUT")))
  fi
  grep -n -i -E '^[0-9]+\. +(load|read) ' "$file" > "$TMPOUT" || true
  while IFS= read -r row; do
    for word in $(printf '%s' "$row" | tr -c 'a-z0-9-\n' ' '); do
      if [ -d "$1/$word" ] && [ -f "$1/$word/SKILL.md" ] && [ "$word" != "$2" ]; then
        bad "$2 D112: step '${row#*:}' loads skill $word inline; use a run_job.py dispatch step"
        case $2 in
          aide-manager-skill-*)
            case $2 in
              "$word"-*) printf 'INFO  %s R197: that load is required by R197; R197 conflicts with D112\n' "$2" ;;
            esac ;;
        esac
      fi
    done
  done < "$TMPOUT"
}

main() {
  root=$aide_root
  target=''
  while [ $# -gt 0 ]; do
    case $1 in
      -h|--help) usage; exit 0 ;;
      --root) [ $# -ge 2 ] || usage_error "--root needs a value"; root=$2; shift 2 ;;
      --all) [ -z "$target" ] || usage_error "give NAME or --all, not both"; target=--all; shift ;;
      -*) usage_error "unknown option: $1" ;;
      *) [ -z "$target" ] || usage_error "give one NAME or --all"; target=$1; shift ;;
    esac
  done
  [ -n "$target" ] || usage_error "give NAME or --all"
  skills=$root/.agents/skills
  [ -d "$skills" ] || usage_error "no skills folder: $skills"
  TMPOUT=$(mktemp)
  trap 'rm -f "$TMPOUT"' EXIT HUP INT TERM
  if [ "$target" = --all ]; then
    missing=''
    for d in "$skills"/*/; do
      n=$(basename -- "$d")
      [ -f "$d/SKILL.md" ] || continue
      if [ -f "$d/workflow.txt" ]; then lint_one "$skills" "$n"; else missing="$missing $n"; fi
    done
    for n in $missing; do printf 'MISSING  %s R202: no workflow.txt\n' "$n"; done
  else
    case $target in */*|*..*) usage_error "bad name: $target" ;; esac
    [ -f "$skills/$target/SKILL.md" ] || usage_error "no such skill: $target"
    lint_one "$skills" "$target"
  fi
  printf 'workflow-lint: %s FAIL\n' "$fails"
  [ "$fails" -eq 0 ]
}

main "$@"
