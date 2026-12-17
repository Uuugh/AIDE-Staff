#!/bin/sh
# shellcheck disable=SC2154 # the aide_ variables come from paths.sh
# lint-all.sh - run lint-skills.sh, lint-agents.sh and lint-common.sh and sum their counts.
# Shell: POSIX sh. Needs: dirname, mktemp.
set -eu
# shellcheck source=/dev/null
. "$(dirname -- "$0")/../../aide-core/scripts/paths.sh"

usage() {
  cat <<'EOF'
Usage: lint-all.sh [--root DIR] [--verbose]
Runs lint-skills.sh, lint-agents.sh and lint-common.sh on DIR. Each linter is found in its skill script folder (see D33).
lint-agents.sh runs with --strict: a missing stub is a failure, not a warning.
Prints the WARN and FAIL lines of the three linters, then one line:
checked=N fail=N warn=N (the sums of the three linters).
The rules are in the linters (see --help of each). lint-common.sh only warns.
--verbose is passed to the linters. --strict is accepted and has no extra effect.
Default DIR: the office root.
Exit: 0 no failures, 1 failures, 2 usage error.
EOF
}

usage_error() { printf 'lint-all.sh: %s\n' "$*" >&2; usage >&2; exit 2; }

fail=0
warn=0
checked=0

run_lint() { # script name; extra args follow
  s=$1
  shift
  path=
  for dir in "$here" "$here/../../aide-manager-skill-build-agent/scripts"; do
    if [ -f "$dir/$s" ]; then path=$dir/$s; break; fi
  done
  if [ -z "$path" ]; then
    printf 'FAIL  %s: not found in the skill script folders\n' "$s"
    fail=$((fail + 1))
    return 0
  fi
  rc=0
  sh "$path" --root "$root" "$@" > "$state_tmp" || rc=$?
  summary=
  while IFS= read -r line; do
    case $line in
      checked=*" fail="*" warn="*) summary=$line ;;
      *) printf '%s\n' "$line" ;;
    esac
  done < "$state_tmp"
  if [ -z "$summary" ] || [ "$rc" -gt 1 ]; then
    printf 'FAIL  %s: failed to run (exit %s)\n' "$s" "$rc"
    fail=$((fail + 1))
    return 0
  fi
  c=${summary#checked=}; c=${c%% *}
  f=${summary#*fail=}; f=${f%% *}
  w=${summary#*warn=}
  checked=$((checked + c))
  fail=$((fail + f))
  warn=$((warn + w))
}

main() {
  root=$aide_root
  verbose=0
  here=$(dirname -- "$0")
  while [ $# -gt 0 ]; do
    case $1 in
      -h|--help) usage; return 0 ;;
      --strict) shift ;;
      --verbose) verbose=1; shift ;;
      --root)
        [ $# -ge 2 ] || usage_error "missing value for --root"
        root=$2; shift 2 ;;
      --root=*) root=${1#*=}; shift ;;
      --) shift; break ;;
      -*) usage_error "unknown option: $1" ;;
      *) usage_error "unexpected argument: $1" ;;
    esac
  done
  [ $# -eq 0 ] || usage_error "unexpected argument: $1"
  [ -d "$root/.agents" ] || usage_error "not found: $root/.agents"
  state_tmp=$(mktemp) || exit 1
  trap 'rm -f "$state_tmp"' EXIT

  vflag=
  if [ "$verbose" -eq 1 ]; then vflag=--verbose; fi
  # shellcheck disable=SC2086
  {
    [ -d "$root/.agents/skills" ] && run_lint lint-skills.sh $vflag
    [ -d "$root/.agents/agents" ] && run_lint lint-agents.sh --strict $vflag
    run_lint lint-common.sh $vflag
  } || true
  printf 'checked=%s fail=%s warn=%s\n' "$checked" "$fail" "$warn"
  [ "$fail" -eq 0 ]
}

main "$@"
