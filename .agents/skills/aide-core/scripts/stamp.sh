#!/bin/sh
# stamp.sh - print "<hr> HH:MM" when a pause longer than GAP seconds has passed.
# Shell: POSIX sh. Needs: date, dirname, mkdir, mv, cat.
set -eu

usage() {
  cat <<'EOF'
Usage: stamp.sh [--gap SECONDS] [--state FILE]
Prints "<hr> HH:MM" when more than SECONDS (default 120) have passed since the last
call, or when no valid earlier call is recorded. Prints nothing otherwise.
Every call records the current time.
Default state file: $AIDE_STATE_DIR/last_reply_ts
  (AIDE_STATE_DIR defaults to $XDG_STATE_HOME/aide, then $HOME/.local/state/aide).
Exit: 0 ok, 1 runtime failure, 2 usage error.
EOF
}

usage_error() { printf 'stamp.sh: %s\n' "$*" >&2; usage >&2; exit 2; }
die() { printf 'stamp.sh: %s\n' "$*" >&2; exit 1; }

main() {
  gap=120
  state=''
  while [ $# -gt 0 ]; do
    case $1 in
      -h|--help) usage; return 0 ;;
      --gap)
        [ $# -ge 2 ] || usage_error "missing value for --gap"
        gap=$2; shift 2 ;;
      --gap=*) gap=${1#*=}; shift ;;
      --state)
        [ $# -ge 2 ] || usage_error "missing value for --state"
        state=$2; shift 2 ;;
      --state=*) state=${1#*=}; shift ;;
      --) shift; break ;;
      -*) usage_error "unknown option: $1" ;;
      *) usage_error "unexpected argument: $1" ;;
    esac
  done
  [ $# -eq 0 ] || usage_error "unexpected argument: $1"
  case $gap in ''|*[!0-9]*) usage_error "--gap must be a non-negative integer" ;; esac

  if [ -z "$state" ]; then
    state=${AIDE_STATE_DIR:-${XDG_STATE_HOME:-${HOME:-/tmp}/.local/state}/aide}/last_reply_ts
  fi

  now=$(date +%s)
  prev=''
  if [ -f "$state" ]; then
    prev=$(cat -- "$state" 2>/dev/null || true)
  fi
  case $prev in ''|*[!0-9]*) prev='' ;; esac

  show=0
  if [ -z "$prev" ]; then
    show=1
  elif [ "$now" -lt "$prev" ]; then
    show=1
  elif [ $((now - prev)) -gt "$gap" ]; then
    show=1
  fi

  mkdir -p -- "$(dirname -- "$state")" || die "cannot create the state folder for $state"
  if ! { printf '%s\n' "$now" > "$state.tmp.$$" && mv -- "$state.tmp.$$" "$state"; }; then
    die "cannot write $state"
  fi

  if [ "$show" -eq 1 ]; then
    printf '<hr> %s\n' "$(date +%H:%M)"
  fi
}

main "$@"
