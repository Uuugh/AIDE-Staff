#!/bin/sh
# launch-check.sh - one verdict before a launch: ALLOW, CAUTION or ASK. Prints ONE line.
#   launch-check.sh claude L5 LW [TASK]   L5, LW = "N% left" of anthropic.five_hour and anthropic.weekly.
#   launch-check.sh claude L5 LW R5 RW [TASK]   R5, RW = the "resets" ISO text of the same two rows
#                                         (e.g. 2026-12-20T17:40:00.000Z). Adds the reset times to the line.
#                                         Calls reading.sh now; with TASK also reading.sh before TASK,
#                                         but only when the launch is allowed (ALLOW or CAUTION).
#   launch-check.sh gemini MODEL          counts today's launches of MODEL in the usage log and
#                                         compares them with the RPD limit in usage-ladder.md.
# Claude: used = 100 - left; CAUTION at 70% used, ASK at 85% used (the worse window counts).
# Gemini: CAUTION at 80% of the daily limit, ASK when the limit is reached.
# Env: USAGE_LOG (default usage.log in the AIDE state folder), AIDE_STATE_DIR (see paths.sh).
# Exit: 0 ALLOW or CAUTION, 1 ASK, 2 usage error.
# shellcheck disable=SC2154 # aide_state comes from paths.sh
set -eu
dir=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
# shellcheck source=/dev/null
. "$dir/../../aide-core/scripts/paths.sh"
gemini_log=${GEMINI_LOG:-$aide_state/gemini-launches.log}
ladder=$dir/../usage-ladder.md
reading=$dir/reading.sh

die() { printf 'launch-check.sh: %s\n' "$*" >&2; exit 2; }
usage_msg() { printf 'usage: launch-check.sh claude L5 LW [R5 RW] [TASK] | launch-check.sh gemini MODEL\n' >&2; exit 2; }
isnum() { awk -v x="$1" 'BEGIN{ exit !(x ~ /^[0-9]+(\.[0-9]+)?$/ && x + 0 <= 100) }'; }
iso_ok() { # ISO text like 2026-12-20T17:40:00.000Z (UTC, Z suffix) -> 0 if it is a real time
  case $1 in
    [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]T[0-9][0-9]:[0-9][0-9]:[0-9][0-9]Z) ;;
    [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]T[0-9][0-9]:[0-9][0-9]:[0-9][0-9].[0-9][0-9][0-9]Z) ;;
    [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]T[0-9][0-9]:[0-9][0-9]Z) ;;
    *) return 1 ;;
  esac
  date -u -d "$1" > /dev/null 2>&1
}
hhmm() { date -u -d "$1" '+%H:%M'; }   # ISO text -> HH:MM (UTC)
dow() { date -u -d "$1" '+%a'; }       # ISO text -> Mon..Sun (UTC)
ok_task() { case $1 in ''|*[!A-Za-z0-9._-]*) return 1 ;; *) return 0 ;; esac; }
used() { awk -v l="$1" 'BEGIN{ printf "%g", 100 - l }'; }
claude_verdict() { # used5h usedweek -> ALLOW|CAUTION|ASK
  awk -v a="$1" -v b="$2" 'BEGIN{ m = (a > b) ? a : b; print (m >= 85 ? "ASK" : (m >= 70 ? "CAUTION" : "ALLOW")) }'
}
daily_limit() { # MODEL -> the RPD number of the ladder row that names MODEL (empty if none)
  awk -v m="$1" '
    /^\|/ && index($0, "`") {
      n = split($0, parts, "`")
      for (i = 2; i <= n; i += 2) {
        id = parts[i]; sub(/#.*/, "", id)
        if (id == m && match($0, /[0-9]+ RPD/)) { print substr($0, RSTART, RLENGTH - 4); exit }
      }
    }' "$ladder"
}
count_today() { # MODEL -> number of Gemini launches logged today for MODEL (suffix #effort ignored)
  [ -f "$gemini_log" ] || { echo 0; return 0; }
  # Gemini's daily limit resets at midnight Pacific time, per project (aistudio rate-limit docs, read 2026-12-15).
  awk -F'|' -v d="$(TZ=America/Los_Angeles date +%Y-%m-%d)" -v m="$1" '
    /^#/ || NF < 2 { next }
    { id = $2; sub(/#.*/, "", id) }
    index($1, d) == 1 && id == m { n++ }
    END { print n + 0 }' "$gemini_log"
}
log_launch() { # MODEL -> one line per allowed launch, read by count_today
  mkdir -p "$(dirname -- "$gemini_log")"
  printf '%s|%s|launch\n' "$(date +%Y-%m-%dT%H:%M:%S)" "$1" >> "$gemini_log"
}

case "${1:-}" in
  claude)
    # Forms (counted after "claude"): L5 LW | L5 LW TASK | L5 LW R5 RW | L5 LW R5 RW TASK
    if [ $# -eq 5 ] || [ $# -eq 6 ]; then
      has_reset=1; r5=$4; rw=$5; task=${6:-}
    elif [ $# -eq 3 ] || [ $# -eq 4 ]; then
      has_reset=0; r5=''; rw=''; task=${4:-}
    else
      usage_msg
    fi
    isnum "$2" || die "L5 must be a number from 0 to 100, got '$2'"
    isnum "$3" || die "LW must be a number from 0 to 100, got '$3'"
    if [ "$has_reset" -eq 1 ]; then
      iso_ok "$r5" || die "R5 must be ISO UTC text like 2026-12-20T17:40:00.000Z, got '$r5'"
      iso_ok "$rw" || die "RW must be ISO UTC text like 2026-12-23T22:00:00.000Z, got '$rw'"
    fi
    if [ $# -eq 4 ] || [ $# -eq 6 ]; then ok_task "$task" || die "TASK must be letters, digits, . _ -"; fi
    if ! line=$(sh "$reading" now "$2" "$3"); then exit 2; fi
    if [ "$has_reset" -eq 1 ]; then
      line="$line; 5h resets $(hhmm "$r5") UTC, week resets $(dow "$rw") $(hhmm "$rw") UTC"
    fi
    verdict=$(claude_verdict "$(used "$2")" "$(used "$3")")
    if [ "$verdict" != ASK ] && [ -n "$task" ]; then
      sh "$reading" before "$task" "$2" "$3" > /dev/null || exit 2
    fi
    printf '%s claude: %s\n' "$verdict" "$line"
    [ "$verdict" != ASK ] || exit 1
    exit 0 ;;
  gemini)
    [ $# -eq 2 ] || usage_msg
    m=${2%%#*}
    [ -n "$m" ] || die "MODEL must not be empty"
    lim=$(daily_limit "$m")
    [ -n "$lim" ] || die "no RPD limit for '$m' in usage-ladder.md"
    n=$(count_today "$m")
    if [ "$n" -ge "$lim" ]; then verdict=ASK
    elif [ $((n * 100)) -ge $((lim * 80)) ]; then verdict=CAUTION
    else verdict=ALLOW; fi
    printf '%s gemini %s: %s of %s daily launches used today\n' "$verdict" "$m" "$n" "$lim"
    if [ "$verdict" != ASK ]; then log_launch "$m"; fi
    [ "$verdict" != ASK ] || exit 1
    exit 0 ;;
  -h|--help)
    sed -n '2,12p' "$0"; exit 0 ;;
  *) usage_msg ;;
esac
