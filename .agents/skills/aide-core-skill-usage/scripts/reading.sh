#!/bin/sh
# reading.sh - thin front for the quota_status numbers. Prints ONE line; nobody reads usage.log.
#   reading.sh now LEFT5H LEFTWEEK [POINTS]      status line; with POINTS also the job estimate
#   reading.sh before TASK LEFT5H LEFTWEEK       remember the reading before a task
#   reading.sh after TASK LEFT5H LEFTWEEK [POINTS] [MODEL]   log both, print the cost in points
# LEFT values are the "N% left" of quota_status (0-100); the script converts them to used.
# Env: AIDE_MODEL (default "Sonnet 5.5"), USAGE_LOG, AIDE_STATE_DIR (see paths.sh).
# shellcheck disable=SC2154 # aide_state comes from paths.sh
set -eu
dir=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
# shellcheck source=/dev/null
. "$dir/../../aide-core/scripts/paths.sh"
usage_sh="$dir/usage.sh"
readings=$aide_state/usage-readings.log

die() { printf 'reading.sh: %s\n' "$*" >&2; exit 2; }
help() { sed -n '2,7p' "$0"; }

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
model=${AIDE_MODEL:-Sonnet 5.5}
ok_task() { case $1 in ''|*[!A-Za-z0-9._-]*) return 1 ;; *) return 0 ;; esac; }

case "${1:-}" in
  now)
    [ $# -eq 3 ] || [ $# -eq 4 ] || die "usage: reading.sh now LEFT5H LEFTWEEK [POINTS]"
    num100 LEFT5H "$2"; num100 LEFTWEEK "$3"
    u5=$(used "$2"); uw=$(used "$3"); st=$(level "$u5" "$uw")
    line="used ${u5}% (5h) ${uw}% (week), status $st"
    if [ $# -eq 4 ]; then
      if ! isnum "$4" || ! awk -v p="$4" 'BEGIN{ exit !(p + 0 > 0) }'; then die "POINTS must be a positive number"; fi
      if est=$(bash "$usage_sh" project "$model" "$4" "$u5" "$uw" 2>&1); then
        line="$line; job ${4} pts: $(printf '%s\n' "$est" | grep -o 'Projected session after-reading: [0-9.]*%' | head -1), $(printf '%s\n' "$est" | tail -1)"
      else
        line="$line; job ${4} pts: no estimate ($(printf '%s\n' "$est" | head -1))"
      fi
    fi
    record now - "$u5" "$uw"
    echo "$line" ;;
  before)
    [ $# -eq 4 ] || die "usage: reading.sh before TASK LEFT5H LEFTWEEK"
    ok_task "$2" || die "TASK must be letters, digits, . _ -"
    num100 LEFT5H "$3"; num100 LEFTWEEK "$4"
    u5=$(used "$3"); uw=$(used "$4")
    mkdir -p "$aide_state"; printf '%s %s\n' "$u5" "$uw" > "$aide_state/usage-pending.$2"
    record "before" "$2" "$u5" "$uw"
    echo "before $2: used ${u5}% (5h) ${uw}% (week), status $(level "$u5" "$uw")" ;;
  after)
    if [ $# -lt 4 ] || [ $# -gt 6 ]; then die "usage: reading.sh after TASK LEFT5H LEFTWEEK [POINTS] [MODEL]"; fi
    ok_task "$2" || die "TASK must be letters, digits, . _ -"
    num100 LEFT5H "$3"; num100 LEFTWEEK "$4"
    pend=$aide_state/usage-pending.$2
    [ -f "$pend" ] || die "no before reading for task $2"
    read -r b5 bw < "$pend"
    u5=$(used "$3"); uw=$(used "$4"); pts=${5:--}; [ -z "${6:-}" ] || model=$6
    if awk -v b="$b5" -v a="$u5" -v c="$bw" -v d="$uw" 'BEGIN{ exit !(a < b || d < c) }'; then
      rm -f "$pend"; die "usage went down (window reset): task $2 not logged"
    fi
    bash "$usage_sh" "$model" "$b5" "$u5" "$bw" "$uw" "$pts" "$2" > /dev/null || { die "usage.sh refused the row"; }
    rm -f "$pend"; record after "$2" "$u5" "$uw"
    awk -v t="$2" -v b="$b5" -v a="$u5" -v c="$bw" -v d="$uw" 'BEGIN{ printf "task %s cost %g points (5h %g -> %g), %g points (week %g -> %g)\n", t, a-b, b, a, d-c, c, d }' ;;
  ''|-h|--help|help) help; [ -n "${1:-}" ] || exit 2 ;;
  *) die "unknown command '$1' (now, before, after)" ;;
esac
