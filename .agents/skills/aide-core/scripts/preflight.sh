#!/bin/sh
# shellcheck disable=SC2154 # the aide_ variables come from paths.sh
# preflight.sh - one-screen check of the tools and paths that AIDE skills use.
# Shell: POSIX sh. Needs: command, head, sed, tr, id.
set -eu
# shellcheck source=/dev/null
. "$(dirname -- "$0")/../../aide-core/scripts/paths.sh"

usage() {
  cat <<'EOF'
Usage: preflight.sh [--require TOOL[,TOOL...]]
Prints the OS, the user, which common tools exist (with versions), and whether
the office, its skills, deliverables and source clone are writable.
With --require, exits 1 when a listed tool is missing.
Exit: 0 ok, 1 a required tool is missing, 2 usage error.
EOF
}

usage_error() { printf 'preflight.sh: %s\n' "$*" >&2; usage >&2; exit 2; }

version_of() {
  case $1 in
    sh) : ;;
    shellcheck) shellcheck --version 2>&1 | sed -n 2p ;;
    *) "$1" --version 2>&1 | head -n 1 | cut -c1-50 ;;
  esac
}

probe() {
  name=$1
  if p=$(command -v "$name" 2>/dev/null); then
    v=$(version_of "$name" || true)
    printf 'ok      %-11s %s%s\n' "$name" "$p" "${v:+  [$v]}"
  else
    printf 'MISSING %s\n' "$name"
  fi
}

path_state() {
  if [ ! -d "$1" ]; then
    printf '%s=missing ' "$1"
  elif [ -w "$1" ]; then
    printf '%s=writable ' "$1"
  else
    printf '%s=read-only ' "$1"
  fi
}

main() {
  require=''
  while [ $# -gt 0 ]; do
    case $1 in
      -h|--help) usage; return 0 ;;
      --require)
        [ $# -ge 2 ] || usage_error "missing value for --require"
        require=$2; shift 2 ;;
      --require=*) require=${1#*=}; shift ;;
      --) shift; break ;;
      -*) usage_error "unknown option: $1" ;;
      *) usage_error "unexpected argument: $1" ;;
    esac
  done
  [ $# -eq 0 ] || usage_error "unexpected argument: $1"

  if [ -r /etc/os-release ]; then
    # shellcheck source=/dev/null
    os=$( . /etc/os-release; printf '%s' "${PRETTY_NAME:-unknown}" )
  else
    os=unknown
  fi
  printf 'os: %s | uid: %s\n' "$os" "$(id -u)"
  for t in sh bash git shellcheck rg jq curl node npm npx python3 docker apk; do
    probe "$t"
  done
  printf 'paths: '
  path_state "$aide_root"
  path_state "$aide_root/.agents/skills"
  path_state "$aide_deliverables"
  path_state "$aide_source"
  printf '\n'

  if [ -n "$require" ]; then
    bad=$(printf '%s\n' "$require" | tr ',' '\n' | while IFS= read -r r; do
      [ -n "$r" ] || continue
      command -v "$r" >/dev/null 2>&1 || printf '%s ' "$r"
    done)
    if [ -n "$bad" ]; then
      printf 'required tool missing: %s\n' "$bad"
      return 1
    fi
  fi
}

main "$@"
