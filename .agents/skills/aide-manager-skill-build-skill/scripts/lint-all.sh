#!/bin/sh
# shellcheck disable=SC2154 # the aide_ variables come from paths.sh
# lint-all.sh - run lint-skills.sh, lint-agents.sh and lint-common.sh and sum their counts.
# Shell: POSIX sh. Needs: dirname, mktemp.
set -eu
# shellcheck source=/dev/null
. "$(dirname -- "$0")/../../aide-core/scripts/paths.sh"

# Print the help text: the usage, the rules and the exit codes.
usage() {
  cat <<'EOF'
Usage: lint-all.sh [--root DIR] [--verbose]
Runs lint-skills.sh, lint-agents.sh and lint-common.sh on DIR. Each linter is found in its skill script folder (see D33).
lint-agents.sh runs with --strict: a missing stub is a failure, not a warning.
Prints the WARN and FAIL lines of the three linters, then one line:
checked=N fail=N warn=N (the sums of the three linters).
The rules are in the linters (see --help of each). lint-common.sh only warns.
R256 (comments): a script that this branch changes gives FAIL; an old script gives WARN
until it is fixed. A change is a diff against main, or a file not yet added to git.
--verbose is passed to the linters. --strict is accepted and has no extra effect.
Default DIR: the office root.
Exit: 0 no failures, 1 failures, 2 usage error.
EOF
}

# Print a usage error to stderr, the help text, and exit 2.
usage_error() { printf 'lint-all.sh: %s\n' "$*" >&2; usage >&2; exit 2; }

fail=0
warn=0
checked=0

run_lint() { # script name; extra args follow
  s=$1
  shift
  path=
  # Look for the linter in this folder, then in the agent build folder.
  for dir in "$here" "$here/../../aide-manager-skill-build-agent/scripts"; do
    if [ -f "$dir/$s" ]; then path=$dir/$s; break; fi
  done
  # A linter that is not found is a failure, not a skip.
  if [ -z "$path" ]; then
    printf 'FAIL  %s: not found in the skill script folders\n' "$s"
    fail=$((fail + 1))
    return 0
  fi
  rc=0
  sh "$path" --root "$root" "$@" > "$state_tmp" || rc=$?
  summary=
  # Print each line of the linter, but keep its summary line for the sums.
  while IFS= read -r line; do
    case $line in
      checked=*" fail="*" warn="*) summary=$line ;;
      *) printf '%s\n' "$line" ;;
    esac
  done < "$state_tmp"
  # No summary line, or exit above 1, means the linter itself broke.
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

# List the scripts (.sh and .py) that this branch changes: a diff against main, and the files not yet in git.
changed_scripts() {
  {
    git -C "$root" diff --name-only main 2>/dev/null || true
    git -C "$root" ls-files --others --exclude-standard 2>/dev/null || true
  } | grep -E '\.(sh|py)$' || true
}

# run_r256: run the tool-comments checks of lint.sh. A miss in a changed script is a FAIL;
# a miss in any other script is a WARN, so the old scripts do not block commit.sh.
run_r256() {
  # A check of lint.sh (commit gate) runs commit.sh, which runs lint-all again: skip the nested pass.
  [ -z "${AIDE_LINT_R256_RUNNING:-}" ] || return 0
  AIDE_LINT_R256_RUNNING=1
  export AIDE_LINT_R256_RUNNING
  lint="$here/../../aide-core-skill-lint/scripts/lint.sh"
  # A missing lint.sh is reported, never a silent pass.
  if [ ! -f "$lint" ]; then
    printf 'WARN  R256: lint.sh not found, comments not checked\n'
    warn=$((warn + 1))
    return 0
  fi
  sh "$lint" --root "$root" </dev/null > "$state_tmp" 2>&1 || true
  changed_scripts > "$changed_tmp"
  # Show each R256 line of lint.sh as FAIL when the file is changed, else as WARN, and count it.
  while IFS= read -r line; do
    case $line in
      "FAIL R256 "*)
        path=${line#FAIL R256 }; path=${path%%:*}
        if grep -qxF -- "$path" "$changed_tmp"; then
          printf 'FAIL  %s\n' "${line#FAIL }"; fail=$((fail + 1))
        else
          printf 'WARN  %s\n' "${line#FAIL }"; warn=$((warn + 1))
        fi ;;
    esac
  done < "$state_tmp"
}

# Run the three linters and the R256 pass on the root, then print the summary line.
main() {
  root=$aide_root
  verbose=0
  here=$(dirname -- "$0")
  # Read the options: --root, --verbose, --strict and --help.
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
  changed_tmp=$(mktemp) || exit 1
  trap 'rm -f "$state_tmp" "$changed_tmp"' EXIT

  vflag=
  if [ "$verbose" -eq 1 ]; then vflag=--verbose; fi
  # shellcheck disable=SC2086
  {
    [ -d "$root/.agents/skills" ] && run_lint lint-skills.sh $vflag
    [ -d "$root/.agents/agents" ] && run_lint lint-agents.sh --strict $vflag
    run_lint lint-common.sh $vflag
  } || true
  # Print the R256 comment misses (FAIL when changed, WARN otherwise) before the summary line.
  run_r256
  printf 'checked=%s fail=%s warn=%s\n' "$checked" "$fail" "$warn"
  [ "$fail" -eq 0 ]
}

main "$@"
