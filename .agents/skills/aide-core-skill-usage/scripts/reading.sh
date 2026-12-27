#!/bin/sh
# reading.sh - thin front for the quota_status numbers. Prints ONE line; nobody reads usage-readings.log.
#   reading.sh now LEFT5H LEFTWEEK      status line: used percent of both windows and ok, caution or ask
# LEFT values are the "N% left" of quota_status (0-100); the script converts them to used.
# Env: AIDE_STATE_DIR (see paths.sh).
# shellcheck disable=SC2154 # aide_state comes from paths.sh
set -eu
dir=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
# shellcheck source=/dev/null
. "$dir/../../aide-core/scripts/paths.sh"
readings=$aide_state/usage-readings.log

die() { printf 'reading.sh: %s\n' "$*" >&2; exit 2; }
help() { sed -n '2,5p' "$0"; }

isnum() { awk -v x="$1" 'BEGIN{ exit !(x ~ /^[0-9]+(\.[0-9]+)?$/) }'; }
num100() { # name value -> prints the value or dies
  isnum "$2" || die "$1 must be a number from 0 to 100, got '$2'"
  awk -v x="$2" 'BEGIN{ exit !(x + 0 <= 100) }' || die "$1 must be a number from 0 to 100, got '$2'"
}
used() { awk -v l="$1" 'BEGIN{ printf "%g", 100 - l }'; }
level() { # used5h usedweek -> ok|caution|ask
  awk -v a="$1" -v b="$2" 'BEGIN{ m = (a > b) ? a : b; print (m >= 85 ? "ask" : (m >= 70 ? "caution" : "ok")) }'
}
record() { # kind task used5h usedweek
  mkdir -p "$aide_state"
  printf '%s|%s|%s|%s|%s\n' "$(date +%Y-%m-%dT%H:%M:%S)" "$1" "$2" "$3" "$4" >> "$readings"
}

case "${1:-}" in
  now)
    # one reading: convert "left" to "used" and print the level
    [ $# -eq 3 ] || die "usage: reading.sh now LEFT5H LEFTWEEK"
    num100 LEFT5H "$2"; num100 LEFTWEEK "$3"
    u5=$(used "$2"); uw=$(used "$3"); st=$(level "$u5" "$uw")
    record now - "$u5" "$uw"
    echo "used ${u5}% (5h) ${uw}% (week), status $st" ;;
  ''|-h|--help|help) help; [ -n "${1:-}" ] || exit 2 ;;
  *) die "unknown command '$1' (now)" ;;
esac
