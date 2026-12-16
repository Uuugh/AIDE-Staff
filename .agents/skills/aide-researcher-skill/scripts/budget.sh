#!/bin/sh
# budget.sh - tool-call budget and stop rule for aide-researcher-skill.
# Shell: POSIX sh. Needs: awk, mkdir.
set -eu

usage() {
  cat <<'EOF'
Usage:
  budget.sh --dir DIR init --max-calls N [--force]
  budget.sh --dir DIR tick [--n K]      count K calls (default 1)
  budget.sh --dir DIR status
Exit: 0 budget remains, 3 budget exhausted (STOP searching, write the report),
      1 runtime failure, 2 usage error.
EOF
}

usage_error() { printf 'budget.sh: %s\n' "$*" >&2; usage >&2; exit 2; }
die() { printf 'budget.sh: %s\n' "$*" >&2; exit 1; }

is_uint() { case $1 in ''|*[!0-9]*) return 1 ;; *) return 0 ;; esac; }

report() {
  # args: max used
  if [ "$2" -ge "$1" ]; then
    printf 'used=%s max=%s EXHAUSTED: stop searching and write the report\n' "$2" "$1"
    return 3
  fi
  printf 'used=%s max=%s remaining=%s\n' "$2" "$1" "$(($1 - $2))"
  return 0
}

main() {
  dir=''; max=''; n=1; force=0; cmd=''
  while [ $# -gt 0 ]; do
    case $1 in
      -h|--help) usage; return 0 ;;
      --force) force=1; shift ;;
      --dir|--max-calls|--n)
        [ $# -ge 2 ] || usage_error "missing value for $1"
        case $1 in --dir) dir=$2 ;; --max-calls) max=$2 ;; --n) n=$2 ;; esac
        shift 2 ;;
      --dir=*) dir=${1#*=}; shift ;;
      --max-calls=*) max=${1#*=}; shift ;;
      --n=*) n=${1#*=}; shift ;;
      --) shift; break ;;
      -*) usage_error "unknown option: $1" ;;
      *)
        [ -z "$cmd" ] || usage_error "unexpected argument: $1"
        cmd=$1; shift ;;
    esac
  done

  [ -n "$dir" ] || usage_error "--dir is required"
  [ -n "$cmd" ] || usage_error "a command is required (init|tick|status)"
  file="$dir/budget.txt"

  case $cmd in
    init)
      is_uint "$max" || usage_error "init needs --max-calls N (non-negative integer)"
      if [ -f "$file" ] && [ "$force" -eq 0 ]; then
        printf 'budget.sh: already initialised (use --force to reset)\n' >&2
        read_state; report "$cur_max" "$cur_used" || return $?
        return 0
      fi
      mkdir -p -- "$dir" || die "cannot create $dir"
      printf 'max=%s\nused=0\n' "$max" > "$file" || die "cannot write $file"
      report "$max" 0 || return $?
      ;;
    tick)
      is_uint "$n" || usage_error "--n must be a non-negative integer"
      [ -f "$file" ] || die "not initialised: run init first"
      read_state
      new=$((cur_used + n))
      printf 'max=%s\nused=%s\n' "$cur_max" "$new" > "$file" || die "cannot write $file"
      report "$cur_max" "$new" || return $?
      ;;
    status)
      [ -f "$file" ] || die "not initialised: run init first"
      read_state
      report "$cur_max" "$cur_used" || return $?
      ;;
    *) usage_error "unknown command: $cmd" ;;
  esac
}

read_state() {
  cur_max=$(awk -F= '$1 == "max" { print $2 }' "$file")
  cur_used=$(awk -F= '$1 == "used" { print $2 }' "$file")
  if ! is_uint "$cur_max" || ! is_uint "$cur_used"; then
    die "corrupt state file: $file"
  fi
}

main "$@"
