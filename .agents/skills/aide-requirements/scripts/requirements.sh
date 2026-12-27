#!/bin/sh
# shellcheck disable=SC2154 # the aide_ variables come from paths.sh
# requirements.sh - the only reader and writer of the rules: table requirements in staff.db; requirements.tsv in git is its export (POSIX sh; needs python3, grep, tr).
set -eu

HERE=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
# The export in git; tsvdb.py writes it after every change (AIDE_REQUIREMENTS_FILE names another file).
FILE=${AIDE_REQUIREMENTS_FILE:-$HERE/requirements.tsv}
export AIDE_REQUIREMENTS_FILE="$FILE"
TSVDB=$HERE/../aide-core-skill-staffdb/scripts/tsvdb.py
# db COMMAND ARGS: the work on the table is done by tsvdb.py.
db() { python3 -I "$TSVDB" "$@"; }
TAB=$(printf '\t')

# Print the help text.
usage() {
  cat <<'USAGE'
Usage: requirements.sh COMMAND [ARGS]

Rules that AIDE agents and skills must follow, in the table requirements of staff.db.
requirements.tsv in git is its export: every change rewrites it, and import loads it.
Columns (tab-separated, header first): id, text, reason, applies_to, status, retired, validate.
validate: comma list of KIND/NAME, a check script or ready tool of aide-core-skill-lint. Empty: no validate.

Commands:
  list [--for TARGET] [--all]   Active rules. With --for: only rules whose applies_to
                                has TARGET or "all". With --all: retired rules too.
  add --text T --reason R --applies-to A [--check C]
                                Add an active rule and print its id (R1, R2, ...).
                                A is all, skill, agent, a script or a file name; comma list allowed.
  retire ID --decision Dn       Set status=retired and the decision id. A rule is never deleted.
  retarget OLD NEW --decision Dn
                                Replace the target OLD with NEW (comma list) in
                                applies_to of the active rules. Text is not changed.
  setcheck ID C                 Set the check of a rule. C "" clears it.
  checks [--for T[,T]]          Active rules as id, tab, check. --for as in list.
  show ID                       Print one rule. Exit 1 if missing.
  check [FILE]                  Validate the table and that the export matches it, or only FILE.
                                Exit 1 and print each problem.
  import [--reset] [FILE]       Load the export (or FILE) into the table. --reset also drops table rules that
                                the file lacks and no job validation uses. The office runs it after an update.
  export [FILE]                 Write the table to the export file.

Exit codes: 0 ok, 1 runtime problem, 2 usage error. SQLite takes the lock.
USAGE
}

# Print an error and exit 1.
die() { printf 'requirements.sh: %s\n' "$*" >&2; exit 1; }
# Print a usage error and exit 2.
usage_error() { printf 'requirements.sh: %s\n' "$*" >&2; printf 'Try: requirements.sh --help\n' >&2; exit 2; }

# no_ctl NAME VALUE : non-empty, no tab, newline or CR
no_ctl() {
  [ -n "$2" ] || usage_error "$1 must not be empty"
  case $2 in
    *"$TAB"*) usage_error "$1 must not contain a tab" ;;
    *'
'*) usage_error "$1 must not contain a newline" ;;
    *"$(printf '\r')"*) usage_error "$1 must not contain a CR" ;;
  esac
}

# check_value VALUE : empty, or comma list of KIND/NAME
check_value() {
  case $1 in
    '') return 0 ;;
    *[!A-Za-z0-9._,/-]*|,*|*,|*,,*) usage_error "bad check: $1" ;;
  esac
  printf '%s\n' "$1" | tr ',' '\n' | grep -qv '^[a-z0-9-]\{1,\}/[A-Za-z0-9_-][A-Za-z0-9._-]*$' &&
    usage_error "bad check, use KIND/NAME: $1"
  return 0
}

# norm_id VALUE : accept 3 or R3, print R3
norm_id() {
  v=${1#R}
  case $v in
    ''|*[!0-9]*) usage_error "bad id: $1" ;;
  esac
  printf 'R%s\n' "$v"
}

# list: the rules, active only unless --all.
cmd_list() {
  target='' all=0
  while [ $# -gt 0 ]; do
    case $1 in
      --for) [ $# -ge 2 ] || usage_error "--for needs a value"; target=$2; shift 2 ;;
      --all) all=1; shift ;;
      *) usage_error "list: unknown argument: $1" ;;
    esac
  done
  db req-list "$target" "$all"
}

# add: check the values and add a rule.
cmd_add() {
  text='' reason='' applies='' check=''
  while [ $# -gt 0 ]; do
    case $1 in
      --text) [ $# -ge 2 ] || usage_error "--text needs a value"; text=$2; shift 2 ;;
      --reason) [ $# -ge 2 ] || usage_error "--reason needs a value"; reason=$2; shift 2 ;;
      --applies-to) [ $# -ge 2 ] || usage_error "--applies-to needs a value"; applies=$2; shift 2 ;;
      --check) [ $# -ge 2 ] || usage_error "--check needs a value"; check=$2; shift 2 ;;
      *) usage_error "add: unknown argument: $1" ;;
    esac
  done
  no_ctl --text "$text"; no_ctl --reason "$reason"; no_ctl --applies-to "$applies"
  case $applies in
    *[!A-Za-z0-9._,-]*|,*|*,|*,,*) usage_error "--applies-to: use all, skill, agent, a script or a file name, comma separated" ;;
  esac
  check_value "$check"
  db req-add "$text" "$reason" "$applies" "$check"
}

# retire: close a rule with a decision id.
cmd_retire() {
  [ $# -ge 1 ] || usage_error "retire needs an ID"
  id=$(norm_id "$1"); shift
  dec=''
  while [ $# -gt 0 ]; do
    case $1 in
      --decision) [ $# -ge 2 ] || usage_error "--decision needs a value"; dec=$2; shift 2 ;;
      *) usage_error "retire: unknown argument: $1" ;;
    esac
  done
  case $dec in
    D[0-9]*) case ${dec#D} in *[!0-9]*) usage_error "bad decision id: $dec" ;; esac ;;
    *) usage_error "retire needs --decision Dn" ;;
  esac
  db req-retire "$id" "$dec"
}

# retarget: change a target in the active rules.
cmd_retarget() {
  { [ $# -eq 4 ] && [ "$3" = --decision ]; } || usage_error "use: retarget OLD NEW --decision Dn"
  old=$1; new=$2; dec=$4
  case $old in ''|*[!A-Za-z0-9._-]*) usage_error "bad target: $old" ;; esac
  case $new in ''|*[!A-Za-z0-9._,-]*|,*|*,|*,,*) usage_error "bad target: $new" ;; esac
  case $dec in
    D[0-9]*) case ${dec#D} in *[!0-9]*) usage_error "bad decision id: $dec" ;; esac ;;
    *) usage_error "retarget needs --decision Dn" ;;
  esac
  db req-retarget "$old" "$new" "$dec"
}

# setcheck: set the check of a rule.
cmd_setcheck() {
  [ $# -eq 2 ] || usage_error "use: setcheck ID CHECK"
  id=$(norm_id "$1"); check_value "$2"
  db req-setcheck "$id" "$2"
}

# checks: id and check of the active rules.
cmd_checks() {
  target=''
  if [ $# -gt 0 ]; then
    { [ $# -eq 2 ] && [ "$1" = --for ]; } || usage_error "use: checks [--for T[,T]]"
    target=$2
  fi
  db req-checks "$target"
}

# show: one rule.
cmd_show() {
  [ $# -eq 1 ] || usage_error "show needs one ID"
  id=$(norm_id "$1")
  db req-show "$id"
}

# check: validate the table and its export, or one file.
cmd_check() {
  [ $# -le 1 ] || usage_error "check takes at most one FILE"
  db req-check "$@"
}

# import: load the export into the table.
cmd_import() {
  db req-import "$@"
}

# export: write the table to the export file.
cmd_export() {
  [ $# -le 1 ] || usage_error "export takes at most one FILE"
  db req-export "$@"
}

[ $# -ge 1 ] || usage_error "missing command"
cmd=$1; shift
case $cmd in
  -h|--help|help) usage ;;
  list) cmd_list "$@" ;;
  add) cmd_add "$@" ;;
  retire) cmd_retire "$@" ;;
  retarget) cmd_retarget "$@" ;;
  show) cmd_show "$@" ;;
  setcheck) cmd_setcheck "$@" ;;
  checks) cmd_checks "$@" ;;
  check) cmd_check "$@" ;;
  import) cmd_import "$@" ;;
  export) cmd_export "$@" ;;
  *) usage_error "unknown command: $cmd" ;;
esac
