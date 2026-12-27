#!/bin/sh
# decisions.sh - append-only shared decision log, table decisions in staff.db (POSIX sh; needs python3, sed, grep).
set -eu

# Print the help text.
usage() {
  cat <<'EOF'
Usage: decisions.sh [--agent NAME] COMMAND [ARGS]

Append-only decision log, one shared table, decisions in staff.db (AIDE_STATE_DIR names the folder, for tests).
The data is private: never commit or export it.
One row per decision: id, agent, date, status, title, tags, decision, why.

Commands:
  add --title T --decision D --why W [--tags A,B] [--supersedes D3,D5] [--date YYYY-MM-DD]
        Add a row as agent NAME (default aide-assistant), print its id.
        Superseded rows get status "superseded by D<new>". Ids are shared by all agents.
  find TERM... [--all]   Rows matching all terms (case-insensitive). Active only unless --all.
  show ID                Print one row (ID: 3 or D3), any agent. Exit 1 if missing.
  list [--all]           One line per row: id, agent, status, title. Active only unless --all.

--agent NAME (aide- + letters, digits, hyphens) sets the author for add.
For find and list it limits output to that agent; without it, all agents show.
Exit codes: 0 ok, 1 runtime problem, 2 usage error. SQLite takes the lock.
EOF
}

# Print an error and exit 1.
die() { printf 'decisions.sh: %s\n' "$*" >&2; exit 1; }
# Print a usage error and exit 2.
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

# The decisions live in the table decisions of staff.db; tsvdb.py reads and writes it (D152).
TSVDB=$(dirname -- "$0")/../../aide-core-skill-staffdb/scripts/tsvdb.py
# Run one tsvdb.py command; it does all the work on the table.
db() { python3 -I "$TSVDB" "$@"; }

# Check the --agent name.
init_paths() {
  case $AGENT in
    aide-*) ;;
    *) usage_error "--agent must start with aide-" ;;
  esac
  case $AGENT in
    *[!A-Za-z0-9-]*) usage_error "--agent allows only letters, digits, hyphens" ;;
  esac
}

# add: check the fields and add the row.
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
  # tsvdb.py numbers the entry, marks the superseded ones and prints the new id, in one transaction.
  db dec-add "$AGENT" "$date" "$title" "$decision" "$why" "$tags" "$(printf '%s' "$supl" | sed 's/^,//;s/,$//')"
}

# agent_filter : print the agent to filter on (empty = all agents)
agent_filter() { if [ "$AGENT_SET" = 1 ]; then printf '%s' "$AGENT"; fi; }

# find: print the rows that hold every term.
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
  # shellcheck disable=SC2086
  set -f; oldifs=$IFS; IFS=$NL
  # shellcheck disable=SC2086
  set -- $terms
  IFS=$oldifs; set +f
  db dec-find "$(agent_filter)" "$all" "$@"
}

# show: print one row.
cmd_show() {
  [ $# -eq 1 ] || usage_error "show needs exactly one ID"
  n=$(norm_id "$1")
  init_paths
  db dec-show "$n"
}

# list: one line per row.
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
  db dec-list "$(agent_filter)" "$all"
}

# Read the global options, then run the command.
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
