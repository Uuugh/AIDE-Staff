#!/bin/sh
# shellcheck disable=SC2154 # the aide_ variables come from paths.sh
# decisions.sh - append-only shared decision log, decisions.tsv (POSIX sh; needs awk, cut, grep, sed, mktemp).
set -eu
# shellcheck source=/dev/null
. "$(dirname -- "$0")/../../aide-core/scripts/paths.sh"

usage() {
  cat <<'EOF'
Usage: decisions.sh [--agent NAME] COMMAND [ARGS]

Append-only decision log, one shared file, decisions.tsv (paths.sh finds it).
AIDE_DECISIONS_FILE names another file (tests). The file is private: never commit it.
One row per decision. Columns, tab-separated:
id, agent, date, status, title, tags, decision, why. Row 1 is the header.
Backslash, tab, newline and CR inside a field are stored as \\, \t, \n, \r.

Commands:
  add --title T --decision D --why W [--tags A,B] [--supersedes D3,D5] [--date YYYY-MM-DD]
        Add a row as agent NAME (default aide-assistant), print its id.
        Superseded rows get status "superseded by D<new>". Ids are shared by all agents.
  find TERM... [--all]   Rows matching all terms (case-insensitive). Active only unless --all.
  show ID                Print one row (ID: 3 or D3), any agent. Exit 1 if missing.
  list [--all]           One line per row: id, agent, status, title. Active only unless --all.

--agent NAME (aide- + letters, digits, hyphens) sets the author for add.
For find and list it limits output to that agent; without it, all agents show.
Exit codes: 0 ok, 1 runtime problem, 2 usage error. No locking: one writer at a time.
EOF
}

die() { printf 'decisions.sh: %s\n' "$*" >&2; exit 1; }
usage_error() { printf 'decisions.sh: %s\n' "$*" >&2; printf 'Try: decisions.sh --help\n' >&2; exit 2; }

NL='
'

# check_text NAME VALUE : non-empty (tabs and newlines are escaped on write)
check_text() {
  case $2 in
    '') usage_error "$1 must not be empty" ;;
  esac
}

# norm_id VALUE : accept 3 or D3, print the number
norm_id() {
  v=${1#D}
  case $v in
    '' | *[!0-9]*) usage_error "bad id: $1" ;;
  esac
  printf '%s\n' "$v" | sed 's/^0*\(.\)/\1/'
}

# Shared awk reader. Variables: mode (find|show|list), all, want; ENV TERMS, AG.
# shellcheck disable=SC2016
AWK_READ='
function unesc(s,   o, i, c, d) {
  o = ""
  for (i = 1; i <= length(s); i++) {
    c = substr(s, i, 1)
    if (c == "\\" && i < length(s)) {
      d = substr(s, ++i, 1)
      if (d == "n") o = o "\n"
      else if (d == "t") o = o "\t"
      else if (d == "r") o = o "\r"
      else o = o d
    } else o = o c
  }
  return o
}
BEGIN {
  FS = "\t"
  nt = split(tolower(ENVIRON["TERMS"]), T, "\n")
  if (ENVIRON["TERMS"] == "") nt = 0
  ag = ENVIRON["AG"]
}
NR == 1 { next }
NF != 8 { printf "decisions.sh: skipping malformed row %d\n", NR > "/dev/stderr"; next }
{
  if (mode == "show") { if ($1 == want) { print block(); found = 1 } ; next }
  if (ag != "" && $2 != ag) next
  if (all != "1" && $4 != "active") next
  if (mode == "list") { print $1 " | " $2 " | " $4 " | " unesc($5); next }
  b = block(); low = tolower(b); ok = 1
  for (i = 1; i <= nt; i++) if (index(low, T[i]) == 0) ok = 0
  if (ok) { if (printed) print ""; print b; printed = 1 }
}
function block(   b) {
  b = "## " $1 " | " $3 " | " unesc($5) "\nAgent: " $2 "\nStatus: " $4
  if ($6 != "") b = b "\nTags: " unesc($6)
  return b "\nDecision: " unesc($7) "\nWhy: " unesc($8)
}
END { if (mode == "show" && !found) exit 1 }
'

# Writer awk for add: rewrite rows (supersede), append the new row. Values come from ENVIRON.
# shellcheck disable=SC2016
AWK_ADD='
function esc(s,   o, i, c) {
  o = ""
  for (i = 1; i <= length(s); i++) {
    c = substr(s, i, 1)
    if (c == "\\") o = o "\\\\"
    else if (c == "\t") o = o "\\t"
    else if (c == "\n") o = o "\\n"
    else if (c == "\r") o = o "\\r"
    else o = o c
  }
  return o
}
BEGIN {
  FS = OFS = "\t"
  n = split(ENVIRON["SUP"], S, ",")
  for (i = 1; i <= n; i++) if (S[i] != "") sup["D" S[i]] = 1
  new = ENVIRON["NEWID"]
}
NR == 1 { print; next }
{ if ($1 in sup) $4 = "superseded by D" new; print }
END {
  print "D" new, ENVIRON["H_AGENT"], ENVIRON["H_DATE"], "active", esc(ENVIRON["H_TITLE"]), \
    esc(ENVIRON["H_TAGS"]), esc(ENVIRON["H_DECISION"]), esc(ENVIRON["H_WHY"])
}
'

LOG=
init_paths() {
  case $AGENT in
    aide-*) ;;
    *) usage_error "--agent must start with aide-" ;;
  esac
  case $AGENT in
    *[!A-Za-z0-9-]*) usage_error "--agent allows only letters, digits, hyphens" ;;
  esac
  LOG=$aide_decisions
  DIR=$(dirname -- "$LOG")
}

cmd_add() {
  title='' decision='' why='' tags='' sup='' date=''
  have_t=0 have_d=0 have_w=0
  while [ $# -gt 0 ]; do
    case $1 in
      --title | --decision | --why | --tags | --supersedes | --date)
        [ $# -ge 2 ] || usage_error "missing value for $1"
        case $1 in
          --title) title=$2; have_t=1 ;;
          --decision) decision=$2; have_d=1 ;;
          --why) why=$2; have_w=1 ;;
          --tags) tags=$2 ;;
          --supersedes) sup=$2 ;;
          --date) date=$2 ;;
        esac
        shift 2 ;;
      --title=* ) title=${1#*=}; have_t=1; shift ;;
      --decision=*) decision=${1#*=}; have_d=1; shift ;;
      --why=*) why=${1#*=}; have_w=1; shift ;;
      --tags=*) tags=${1#*=}; shift ;;
      --supersedes=*) sup=${1#*=}; shift ;;
      --date=*) date=${1#*=}; shift ;;
      *) usage_error "unknown argument for add: $1" ;;
    esac
  done
  [ "$have_t$have_d$have_w" = 111 ] || usage_error "add needs --title, --decision and --why"
  check_text --title "$title"
  check_text --decision "$decision"
  check_text --why "$why"
  if [ -n "$tags" ]; then
    tags=$(printf '%s' "$tags" | sed 's/[[:space:]]*,[[:space:]]*/, /g')
  fi
  if [ -z "$date" ]; then date=$(date +%Y-%m-%d); fi
  printf '%s' "$date" | grep -Eq '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' ||
    usage_error "--date must be YYYY-MM-DD"

  supl=
  if [ -n "$sup" ]; then
    oldifs=$IFS; IFS=,
    # shellcheck disable=SC2086
    set -- $sup
    IFS=$oldifs
    for s in "$@"; do
      s=$(printf '%s' "$s" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')
      n=$(norm_id "$s")
      supl="$supl,$n"
    done
    supl="$supl,"
  fi

  init_paths
  aide_need_writable "$DIR"
  mkdir -p -- "$DIR" || die "cannot create $DIR"
  if [ ! -s "$LOG" ]; then
    printf 'id\tagent\tdate\tstatus\ttitle\ttags\tdecision\twhy\n' >"$LOG" || die "cannot create $LOG"
  fi

  ids=$(sed 1d "$LOG" | cut -f1 | sed -n 's/^D\([0-9][0-9]*\)$/\1/p')
  maxid=$(printf '%s\n' "$ids" | awk 'BEGIN{m=0} $1+0>m{m=$1+0} END{print m}')
  newid=$((maxid + 1))

  if [ -n "$supl" ]; then
    rest=${supl#,}
    while [ -n "$rest" ]; do
      n=${rest%%,*}
      rest=${rest#*,}
      printf '%s\n' "$ids" | grep -qx "$n" || die "cannot supersede missing id D$n"
    done
  fi

  tmp=$(mktemp "$DIR/.decisions.XXXXXX") || die "mktemp failed"
  trap 'rm -f -- "$tmp"' EXIT HUP INT TERM

  SUP=$supl NEWID=$newid H_AGENT=$AGENT H_DATE=$date H_TITLE=$title H_TAGS=$tags \
    H_DECISION=$decision H_WHY=$why awk "$AWK_ADD" "$LOG" >"$tmp" || die "rewrite failed"

  chmod 644 "$tmp" 2>/dev/null || true
  mv -- "$tmp" "$LOG" || die "cannot replace $LOG"
  trap - EXIT HUP INT TERM
  printf 'D%s\n' "$newid"
}

# agent_filter : print the agent to filter on (empty = all agents)
agent_filter() { if [ "$AGENT_SET" = 1 ]; then printf '%s' "$AGENT"; fi; }

cmd_find() {
  all=0 terms=
  while [ $# -gt 0 ]; do
    case $1 in
      --all) all=1 ;;
      --) shift; break ;;
      -*) usage_error "unknown option for find: $1" ;;
      *) terms=${terms:+$terms$NL}$1 ;;
    esac
    shift
  done
  for t in "$@"; do terms=${terms:+$terms$NL}$t; done
  [ -n "$terms" ] || usage_error "find needs at least one TERM"
  init_paths
  [ -f "$LOG" ] || return 0
  AG=$(agent_filter) TERMS=$terms awk -v mode=find -v all="$all" "$AWK_READ" "$LOG"
}

cmd_show() {
  [ $# -eq 1 ] || usage_error "show needs exactly one ID"
  n=$(norm_id "$1")
  init_paths
  [ -f "$LOG" ] || die "no log file: $LOG"
  awk -v mode=show -v want="D$n" "$AWK_READ" "$LOG" || die "no such entry: D$n"
}

cmd_list() {
  all=0
  while [ $# -gt 0 ]; do
    case $1 in
      --all) all=1 ;;
      *) usage_error "unknown argument for list: $1" ;;
    esac
    shift
  done
  init_paths
  [ -f "$LOG" ] || return 0
  AG=$(agent_filter) awk -v mode=list -v all="$all" "$AWK_READ" "$LOG"
}

main() {
  AGENT=aide-assistant AGENT_SET=0
  while [ $# -gt 0 ]; do
    case $1 in
      -h | --help) usage; return 0 ;;
      --agent)
        [ $# -ge 2 ] || usage_error "missing value for --agent"
        AGENT=$2; AGENT_SET=1; shift 2 ;;
      --agent=*) AGENT=${1#*=}; AGENT_SET=1; shift ;;
      --) shift; break ;;
      -*) usage_error "unknown option: $1" ;;
      *) break ;;
    esac
  done
  [ $# -gt 0 ] || usage_error "missing command (add, find, show, list)"
  cmd=$1; shift
  case $cmd in
    add) cmd_add "$@" ;;
    find) cmd_find "$@" ;;
    show) cmd_show "$@" ;;
    list) cmd_list "$@" ;;
    help) usage ;;
    *) usage_error "unknown command: $cmd" ;;
  esac
}

main "$@"
