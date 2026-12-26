#!/bin/sh
# pii-check.sh - run layer 1 then layer 2 on a file of prompt text.
# Shell: POSIX sh. Exit: 0 clean (or layer 2 absent with a warning), 10 finding, 2 usage.
set -eu

usage() {
  cat <<'EOF'
Usage: pii-check.sh TEXTFILE
Runs pii-secrets.py then pii-names.py on TEXTFILE. Findings go to stderr.
Exit: 0 clean (or layer 2 absent with a warning), 10 finding, 2 usage error.
EOF
}

usage_error() {
  printf 'pii-check.sh: %s\n' "$*" >&2
  usage >&2
  exit 2
}

main() {
  case $1 in
    -h|--help) usage; return 0 ;;
  esac
  [ $# -eq 1 ] || usage_error "expected one text file, got $# arguments"
  if [ ! -f "$1" ] || [ ! -r "$1" ]; then
    usage_error "cannot read file: $1"
  fi
  here=$(dirname -- "$0")

  r1=0
  python3 "$here/pii-secrets.py" < "$1" > /dev/null || r1=$?
  case $r1 in
    0|10) ;;
    2) usage_error 'layer 1 usage error' ;;
    *) printf 'pii-check.sh: layer 1 failed (%s)\n' "$r1" >&2; return 1 ;;
  esac

  r2=0
  python3 "$here/pii-names.py" < "$1" > /dev/null || r2=$?
  case $r2 in
    0) ;;
    3) printf 'warning: presidio not installed; names not checked\n' >&2 ;;
    10) ;;
    2) usage_error 'layer 2 usage error' ;;
    *) printf 'pii-check.sh: layer 2 failed (%s)\n' "$r2" >&2; return 1 ;;
  esac

  if [ "$r1" -eq 10 ] || [ "$r2" -eq 10 ]; then
    return 10
  fi
  return 0
}

if [ $# -eq 0 ]; then
  usage_error 'missing text file'
fi
main "$@"
