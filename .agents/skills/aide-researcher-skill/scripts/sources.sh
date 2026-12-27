#!/bin/sh
# sources.sh - append-only source sources (TSV) for aide-researcher-skill.
# Shell: POSIX sh. Needs: awk, tr, wc, mkdir. Single writer assumed (no locking).
set -eu

usage() {
  cat <<'EOF'
Usage:
  sources.sh --dir DIR add --url URL --tier primary|secondary|community
            [--title TEXT] [--date YYYY-MM-DD] [--note TEXT]
  sources.sh --dir DIR list
  sources.sh --dir DIR has ID
Adds are idempotent by URL: re-adding prints the existing ID.
Columns: id, url, tier, title, date, note. IDs are S1, S2, ...
Exit: 0 ok, 1 runtime failure (has: not found), 2 usage error.
EOF
}

usage_error() { printf 'sources.sh: %s\n' "$*" >&2; usage >&2; exit 2; }
die() { printf 'sources.sh: %s\n' "$*" >&2; exit 1; }
clean() { printf '%s' "$1" | tr '\t\r\n' '   '; }

main() {
  dir=''; url=''; tier=''; title=''; date=''; note=''; cmd=''; arg=''
  while [ $# -gt 0 ]; do
    case $1 in
      -h|--help) usage; return 0 ;;
      --dir|--url|--tier|--title|--date|--note)
        [ $# -ge 2 ] || usage_error "missing value for $1"
        case $1 in
          --dir) dir=$2 ;; --url) url=$2 ;; --tier) tier=$2 ;;
          --title) title=$2 ;; --date) date=$2 ;; --note) note=$2 ;;
        esac
        shift 2 ;;
      --dir=*) dir=${1#*=}; shift ;;
      --url=*) url=${1#*=}; shift ;;
      --tier=*) tier=${1#*=}; shift ;;
      --title=*) title=${1#*=}; shift ;;
      --date=*) date=${1#*=}; shift ;;
      --note=*) note=${1#*=}; shift ;;
      --) shift; break ;;
      -*) usage_error "unknown option: $1" ;;
      *)
        if [ -z "$cmd" ]; then cmd=$1
        elif [ -z "$arg" ]; then arg=$1
        else usage_error "unexpected argument: $1"
        fi
        shift ;;
    esac
  done

  [ -n "$dir" ] || usage_error "--dir is required"
  [ -n "$cmd" ] || usage_error "a command is required (add|list|has)"
  sources="$dir/sources.tsv"

  case $cmd in
    add)
      [ -n "$url" ] || usage_error "add needs --url"
      case $url in http://*|https://*) ;; *) usage_error "--url must start with http:// or https://" ;; esac
      case $tier in primary|secondary|community) ;; *) usage_error "--tier must be primary, secondary or community" ;; esac
      if [ -n "$date" ]; then
        case $date in
          [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]) ;;
          *) usage_error "--date must be YYYY-MM-DD" ;;
        esac
      fi
      mkdir -p -- "$dir" || die "cannot create $dir"
      [ -f "$sources" ] || : > "$sources" || die "cannot create $sources"
      existing=$(U=$url awk -F '\t' '$2 == ENVIRON["U"] { print $1; exit }' "$sources")
      if [ -n "$existing" ]; then
        printf '%s\n' "$existing"
        printf 'sources.sh: already present: %s\n' "$existing" >&2
        return 0
      fi
      n=$(wc -l < "$sources" | tr -d ' ')
      id="S$((n + 1))"
      printf '%s\t%s\t%s\t%s\t%s\t%s\n' \
        "$id" "$(clean "$url")" "$tier" "$(clean "$title")" "$(clean "$date")" "$(clean "$note")" >> "$sources"
      printf '%s\n' "$id"
      ;;
    list)
      if [ -s "$sources" ]; then cat -- "$sources"; else printf '(empty)\n'; fi
      ;;
    has)
      [ -n "$arg" ] || usage_error "has needs an ID"
      [ -f "$sources" ] || return 1
      I=$arg awk -F '\t' '$1 == ENVIRON["I"] { f = 1 } END { exit !f }' "$sources"
      ;;
    *) usage_error "unknown command: $cmd" ;;
  esac
}

main "$@"
