#!/bin/sh
# launch-check.sh - one verdict before a launch: ALLOW, CAUTION or ASK. Prints ONE line.
#   launch-check.sh claude L5 LW [TASK [TYPE SIZE]]   L5, LW = "N% left" of anthropic.five_hour and anthropic.weekly.
#   launch-check.sh claude L5 LW R5 RW [TASK [TYPE SIZE]]   R5, RW = the "resets" ISO text of the same two rows
#                                         (e.g. 2026-12-20T17:40:00.000Z). Adds the reset times to the line.
#                                         Calls reading.sh now; with TASK also reading.sh before TASK,
#                                         but only when the launch is allowed (ALLOW or CAUTION).
#                                         TYPE SIZE (after TASK): one more line "estimate TYPE SIZE: n=N mean_pct=M low_conf=yes|no".
#   launch-check.sh gemini MODEL          counts today's launches of MODEL in the usage log and
#                                         compares them with the RPD limit in usage-ladder.md.
# Claude: used = 100 - left; CAUTION at 70% used, ASK at 85% used (the worse window counts).
# Gemini: CAUTION at 80% of the daily limit, ASK when the limit is reached.
# History: after a verdict that is not ASK, each window is recorded in the staff store (usage_reading):
#   claude: anthropic five_hour and weekly; gemini: provider gemini, window daily:MODEL, pct_left = share of the
#   daily limit still unused before this launch. A missing store gives a warning on stderr; the verdict stays.
# Sources: the usage_source table of the staff store says which tool checks each provider (anthropic, gemini).
#   tool openusage (enabled=1) runs its command first; never hub, cookies or update. Its output is not read yet.
# Env: USAGE_LOG (default usage.log in the AIDE state folder), AIDE_STATE_DIR (see paths.sh), AIDE_MODEL.
# Exit: 0 ALLOW or CAUTION, 1 ASK, 2 usage error.
# shellcheck disable=SC2154 # aide_state comes from paths.sh
set -eu
dir=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
# shellcheck source=/dev/null
. "$dir/../../aide-core/scripts/paths.sh"
gemini_log=${GEMINI_LOG:-$aide_state/gemini-launches.log}
ladder=$dir/../usage-ladder.md
reading=$dir/reading.sh
staff=$dir/../../aide-assistant-skill-todo/scripts/staffdb.py
staff_db=$aide_state/staff.db
estimate_model=${AIDE_MODEL:-Sonnet 5.5}

die() { printf 'launch-check.sh: %s\n' "$*" >&2; exit 2; }
usage_msg() { printf 'usage: launch-check.sh claude L5 LW [R5 RW] [TASK [TYPE SIZE]] | launch-check.sh gemini MODEL\n' >&2; exit 2; }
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
warn() { printf 'launch-check.sh: %s\n' "$*" >&2; }
no_store() { printf 'launch-check.sh: no staff store at %s: %s\n' "$staff_db" "$1" >&2; }
source_row() { # PROVIDER -> "tool<TAB>enabled<TAB>command" from the usage_source table; empty if none
  [ -f "$staff_db" ] || return 0
  if ! rows=$(python3 -I "$staff" source-list 2>/dev/null); then
    warn "source table unreadable for $1; using the quota verdict"; return 0
  fi
  printf '%s\n' "$rows" | awk -F'\t' -v p="$1" '$1 == p { printf "%s\t%s\t%s\n", $2, $4, $3; exit }'
}
openusage_check() { # PROVIDER -> runs the openusage command of the table when it is enabled.
  # Never fails the launch: a missing or failing tool only warns; the verdict is the quota or local one.
  # Exits 2 when the command names hub, cookies or the update check, or is not an openusage command.
  row=$(source_row "$1")
  [ -n "$row" ] || return 0
  tool=$(printf '%s\n' "$row" | cut -f1)
  enabled=$(printf '%s\n' "$row" | cut -f2)
  cmd=$(printf '%s\n' "$row" | cut -f3)
  if [ "$tool" != openusage ] || [ "$enabled" != 1 ]; then return 0; fi
  lc=$(printf '%s' "$cmd" | tr '[:upper:]' '[:lower:]')
  case $lc in
    *hub*) die "source for $1 refused: its openusage command names hub" ;;
    *cookie*) die "source for $1 refused: its openusage command names cookies" ;;
    *update*) die "source for $1 refused: its openusage command names the update check" ;;
  esac
  case $cmd in
    '') die "source for $1 has no openusage command" ;;
    *[!A-Za-z0-9._' '-]*) die "source for $1: the command may hold only letters, digits, . _ - and spaces" ;;
    openusage|openusage\ *) ;;
    *) die "source for $1: the command must start with openusage" ;;
  esac
  if ! command -v openusage > /dev/null 2>&1; then
    warn "openusage is not on PATH; using the quota verdict for $1"; return 0
  fi
  # The words of the table command, split without globbing; the first word is openusage (checked above).
  # shellcheck disable=SC2086 # word splitting is the point; the charset check above keeps it to plain words
  if ! ( set -f; set -- $cmd; exec "$@" ) > /dev/null 2>&1; then
    warn "openusage command failed for $1; using the quota verdict"
  fi
  return 0
}
record_reading() { # PROVIDER WINDOW PCT_LEFT RESETS_AT SOURCE -> one usage_reading row; a failure only warns
  if [ ! -f "$staff_db" ]; then no_store "reading not recorded"; return 0; fi
  python3 -I "$staff" reading-add "$1" "$2" "$3" "$4" "$5" > /dev/null 2>&1 ||
    printf 'launch-check.sh: reading %s %s not recorded (store error)\n' "$1" "$2" >&2
  return 0
}
estimate_line() { # TYPE SIZE -> "estimate TYPE SIZE: n=N mean_pct=M low_conf=yes|no"; never fails
  if [ ! -f "$staff_db" ]; then no_store "no estimate"; printf 'estimate %s %s: no estimate\n' "$1" "$2"; return 0; fi
  est=$(python3 -I "$staff" estimate "$1" "$2" "$estimate_model" 2> /dev/null) || est=''
  fields=$(printf '%s\n' "$est" | awk '{ for (i = 1; i <= NF; i++) if ($i ~ /^(n|mean_pct|low_conf)=/) out = out (out == "" ? "" : " ") $i }
    END { print out }')
  if [ -n "$fields" ]; then printf 'estimate %s %s: %s\n' "$1" "$2" "$fields"
  else printf 'estimate %s %s: no estimate\n' "$1" "$2"; fi
  return 0
}

case "${1:-}" in
  claude)
    # Forms (counted after "claude"): L5 LW [TASK [TYPE SIZE]] | L5 LW R5 RW [TASK [TYPE SIZE]]
    # A reset time is the one argument with a colon; a task has no colon, so the forms cannot mix up.
    [ $# -ge 3 ] || usage_msg
    l5=$2; lw=$3; shift 3
    has_reset=0; r5=''; rw=''
    case ${1:-} in
      *:*) [ $# -ge 2 ] || usage_msg; has_reset=1; r5=$1; rw=$2; shift 2 ;;
    esac
    task=''; rtype=''; size=''
    case $# in
      0) ;;
      1) task=$1 ;;
      3) task=$1; rtype=$2; size=$3 ;;
      *) usage_msg ;;
    esac
    isnum "$l5" || die "L5 must be a number from 0 to 100, got '$l5'"
    isnum "$lw" || die "LW must be a number from 0 to 100, got '$lw'"
    openusage_check anthropic
    if [ "$has_reset" -eq 1 ]; then
      iso_ok "$r5" || die "R5 must be ISO UTC text like 2026-12-20T17:40:00.000Z, got '$r5'"
      iso_ok "$rw" || die "RW must be ISO UTC text like 2026-12-23T22:00:00.000Z, got '$rw'"
    fi
    if [ -n "$task" ]; then ok_task "$task" || die "TASK must be letters, digits, . _ -"; fi
    if [ -n "$rtype" ]; then ok_task "$rtype" || die "TYPE must be letters, digits, . _ -"; ok_task "$size" || die "SIZE must be letters, digits, . _ -"; fi
    if ! line=$(sh "$reading" now "$l5" "$lw"); then exit 2; fi
    if [ "$has_reset" -eq 1 ]; then
      line="$line; 5h resets $(hhmm "$r5") UTC, week resets $(dow "$rw") $(hhmm "$rw") UTC"
    fi
    verdict=$(claude_verdict "$(used "$l5")" "$(used "$lw")")
    if [ "$verdict" != ASK ] && [ -n "$task" ]; then
      sh "$reading" before "$task" "$l5" "$lw" > /dev/null || exit 2
    fi
    printf '%s claude: %s\n' "$verdict" "$line"
    if [ "$verdict" != ASK ]; then
      record_reading anthropic five_hour "$l5" "$r5" "launch-check claude"
      record_reading anthropic weekly "$lw" "$rw" "launch-check claude"
    fi
    if [ -n "$rtype" ]; then estimate_line "$rtype" "$size"; fi
    [ "$verdict" != ASK ] || exit 1
    exit 0 ;;
  gemini)
    [ $# -eq 2 ] || usage_msg
    m=${2%%#*}
    [ -n "$m" ] || die "MODEL must not be empty"
    openusage_check gemini
    lim=$(daily_limit "$m")
    [ -n "$lim" ] || die "no RPD limit for '$m' in usage-ladder.md"
    n=$(count_today "$m")
    if [ "$n" -ge "$lim" ]; then verdict=ASK
    elif [ $((n * 100)) -ge $((lim * 80)) ]; then verdict=CAUTION
    else verdict=ALLOW; fi
    printf '%s gemini %s: %s of %s daily launches used today\n' "$verdict" "$m" "$n" "$lim"
    if [ "$verdict" != ASK ]; then
      left=$(awk -v a="$n" -v b="$lim" 'BEGIN{ printf "%g", (b - a) * 100 / b }')
      record_reading gemini "daily:$m" "$left" "" "launch-check gemini"
      log_launch "$m"
    fi
    [ "$verdict" != ASK ] || exit 1
    exit 0 ;;
  -h|--help)
    sed -n '2,12p' "$0"; exit 0 ;;
  *) usage_msg ;;
esac
