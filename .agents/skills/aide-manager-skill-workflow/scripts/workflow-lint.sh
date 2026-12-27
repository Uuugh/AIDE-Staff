#!/bin/sh
# shellcheck disable=SC2154 # the aide_ variables come from paths.sh
# workflow-lint.sh - check the workflow.txt files of the hierarchy (aide-manager-skill-workflow, D177).
# Shell: POSIX sh. Needs: awk, grep, sed, tr, mktemp.
set -eu
here=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
# shellcheck source=/dev/null
. "$here/../../aide-core/scripts/paths.sh"
# shellcheck source=/dev/null
. "$here/workflow-chain.sh"

# usage: print the help text.
usage() {
  cat <<'EOF2'
Usage: workflow-lint.sh [--root DIR] NAME | top | --all
Checks the workflow.txt of NAME (a skill folder name), of the top (.agents/skills/workflow.txt),
or of each skill that has one (--all). A skill with no workflow.txt adds no steps: that is no finding.
A file holds only step lines "NUM. text"; NUM is N, N.M or N.M.K with no leading zero.
  FAIL format:  a line is not a step line (a title, a comment or a blank line is not allowed),
                or a number part has a leading zero.
  FAIL order:   the numbers of a file do not rise, or a number is used twice.
  FAIL parent:  the step N.k has no step N in the file or in a workflow above it in the chain, or a
                skill below the top uses a plain number N (it must number under a parent step).
  FAIL chain:   a number is already used by a workflow above in the chain.
  FAIL top:     the top file is not the four steps 1 to 4 with [gate] on step 4.
  FAIL gate:    [gate] is not the last text of its line, or a step is only "[gate]".
  FAIL D112:    a step starts with Load or Read and names an existing skill (a path such as
                aide-core/SKILL.md names a file, not a call).
  INFO flat:    the file is in the old flat format (a "Workflow of" title line). It is not checked
                and it adds no steps to the chain until it is moved.
The chain of a skill is its name read upward, see workflow-chain.sh.
Default DIR: the office root.
Exit: 0 no FAIL, 1 a FAIL, 2 usage error.
EOF2
}

# usage_error: print a message and the help, then stop with exit code 2.
usage_error() { printf 'workflow-lint.sh: %s\n' "$*" >&2; usage >&2; exit 2; }

fails=0
# bad: print one FAIL line and count it.
bad() { printf 'FAIL  %s\n' "$*"; fails=$((fails + 1)); }

# label ENTRY: the name shown in a finding.
label() { if [ "$1" = . ]; then printf 'top\n'; else printf '%s\n' "$1"; fi; }

# lint_one SKILLS ENTRY SHOW_FLAT_ANCESTORS: check the workflow file of one entry against its chain.
lint_one() {
  sk=$1; e=$2; lab=$(label "$e")
  file=$sk/$(wf_rel "$e")
  [ -f "$file" ] || return 0
  if wf_is_flat "$file"; then
    printf 'INFO  %s flat: old format, not checked\n' "$lab"
    return 0
  fi
  # The numbers of the workflow files above this one.
  printf '0\n' > "$TMPANC"
  for c in $(wf_chain "$sk" "$e"); do
    [ "$c" != "$e" ] || continue
    cf=$sk/$(wf_rel "$c")
    [ -f "$cf" ] || continue
    if wf_is_flat "$cf"; then
      [ "$3" = yes ] && printf 'INFO  %s flat: old format, adds no steps to the chain of %s\n' "$(label "$c")" "$lab"
      continue
    fi
    wf_numbers "$cf" >> "$TMPANC"
  done
  awk -v n="$lab" -v top="$([ "$e" = . ] && echo 1 || echo 0)" "$WF_AWK_LIB"'
    FNR == NR { anc[$0] = 1; next }
    {
      line[FNR] = $0; total = FNR
    }
    END {
      last = ""
      for (i = 1; i <= total; i++) {
        s = line[i]
        if (s !~ /^[0-9]+(\.[0-9]+)*\. [^ ]/) { printf "FAIL  %s format: line %d is not \"NUM. text\"\n", n, i; continue }
        num = s; sub(/ .*/, "", num); sub(/\.$/, "", num)
        body = s; sub(/^[^ ]+ /, "", body)
        np = split(num, part, ".")
        for (j = 1; j <= np; j++) if (part[j] !~ /^[1-9][0-9]*$/) { printf "FAIL  %s format: line %d has a leading zero or a zero in %s\n", n, i, num; break }
        if (body ~ /\[gate\]/ && body !~ /[^ ] \[gate\]$/) printf "FAIL  %s gate: line %d needs text, then [gate] last\n", n, i
        k = key(num)
        if (num in own) printf "FAIL  %s order: line %d uses step %s twice\n", n, i, num
        else if (last != "" && k < last) printf "FAIL  %s order: line %d has step %s after a higher number\n", n, i, num
        own[num] = 1
        if (k > last) last = k
        nums[++cnt] = num; at[cnt] = i
        if (num in anc) printf "FAIL  %s chain: line %d: step %s is used by a workflow above\n", n, i, num
        gate[num] = (body ~ /\[gate\]$/)
      }
      for (c = 1; c <= cnt; c++) {
        num = nums[c]
        if (top) continue
        if (num !~ /\./) { printf "FAIL  %s parent: line %d: step %s is a plain number; number under a parent step, such as 2.1\n", n, at[c], num; continue }
        p = num; sub(/\.[0-9]+$/, "", p)
        if (!(p in own) && !(p in anc)) printf "FAIL  %s parent: line %d: step %s has no step %s above it in the chain\n", n, at[c], num, p
      }
      if (top) {
        if (cnt != 4 || !("1" in own) || !("2" in own) || !("3" in own) || !("4" in own) || !gate["4"])
          printf "FAIL  %s top: the top file is the four steps 1 to 4, with [gate] on step 4\n", n
      }
    }' "$TMPANC" "$file" > "$TMPOUT"
  if [ -s "$TMPOUT" ]; then
    cat "$TMPOUT"
    fails=$((fails + $(wc -l < "$TMPOUT")))
  fi
  # A step that loads or reads a skill inline breaks D112. A path (word followed by /) is a file.
  grep -n -i -E '^[0-9]+(\.[0-9]+)*\. +(load|read) ' "$file" > "$TMPOUT" || true
  while IFS= read -r row; do
    for word in $(printf '%s' "${row#*:}" | sed 's/[a-z0-9-]*\///g' | tr -c 'a-z0-9-\n' ' '); do
      if [ -f "$sk/$word/SKILL.md" ] && [ "$word" != "$e" ]; then
        bad "$lab D112: step '${row#*:}' loads skill $word inline; use a run_job.py dispatch step"
      fi
    done
  done < "$TMPOUT"
  return 0
}

# main: read the options, then run the command.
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
  TMPANC=$(mktemp)
  trap 'rm -f "$TMPOUT" "$TMPANC"' EXIT HUP INT TERM
  if [ "$target" = --all ]; then
    lint_one "$skills" . no
    for n in $(wf_all_skills "$skills"); do lint_one "$skills" "$n" no; done
  else
    case $target in
      top) lint_one "$skills" . yes ;;
      */*|*..*) usage_error "bad name: $target" ;;
      *)
        [ -f "$skills/$target/SKILL.md" ] || usage_error "no such skill: $target"
        lint_one "$skills" "$target" yes ;;
    esac
  fi
  printf 'workflow-lint: %s FAIL\n' "$fails"
  [ "$fails" -eq 0 ]
}

main "$@"
