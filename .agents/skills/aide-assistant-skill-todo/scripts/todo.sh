#!/bin/sh
# shellcheck disable=SC2154 # the aide_ variables come from paths.sh
# todo.sh - track and gate the workflow steps of a task (the gate commands only; Jobs 140 and 145 move them).
# Shell: POSIX sh. Needs: python3 (store), mktemp. The tasks live in the staff store (staffdb.py).
# The to-do list commands (list, next, add, done, reopen, edit, focus, remove, ack, import-list) and page are gone.
# Exit codes: 0 ok, 1 refused or runtime failure, 2 usage error.
set -eu
# shellcheck source=/dev/null
. "$(dirname -- "$0")/../../aide-core/scripts/paths.sh"

ROOT=$aide_deliverables
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
LIB=$HERE/../../aide-core-skill-librarian/scripts/librarian.sh
LIST=staff-todo
LOCK=''

# Print the help text.
usage() {
	cat <<USAGE
Usage: todo.sh [--list NAME] COMMAND
  assign TASK AGENT                      give a task to an agent
  load TASK --file WORKFLOWFILE          store the workflow of the task
  report TASK STEP --note TEXT [--evidence PATH]  agent: the next step is done (note: one line, 80 characters)
                                         a gate step then waits for ok; any other step is done
  ok TASK STEP                           assistant: approve a reported step
  reject TASK STEP --why TEXT            assistant: send a reported step back
  status [TASK]                          show steps; flag STALE workflows
  launch TASK STEP --model M --gate LINE record a launch; refused unless the gate line allows it and names M
A step in WORKFLOWFILE is a line with no indent: "1.1 Title", "2. Title" or "[ ] 1.2 Title".
A step line that ends in " [gate]" is a gate: the next report is refused until ok.
A file with no mark has no gate.
State: the staff store, \$AIDE_STATE_DIR/staff.db (tasks, steps, history); the lock folder
$ROOT/$LIST.d. The old to-do list commands and the to-do page are retired (Job 83): the backlog is the
jobs with status backlog in staff.db.
A TASK that is a librarian task id also keeps workflow.txt and its events in that folder.
Exit: 0 ok, 1 refused or runtime failure, 2 usage error.
USAGE
}

# Print an error and exit 1.
die() { printf 'todo: %s\n' "$*" >&2; exit 1; }
# Print a usage error and exit 2.
bad() { printf 'todo: %s\nTry: todo.sh --help\n' "$*" >&2; exit 2; }
# Release the lock this run holds, if any.
unlock() { [ -z "$LOCK" ] || { rm -f -- "$LOCK/pid"; rmdir -- "$LOCK" 2>/dev/null || :; }; LOCK=''; }
# On exit, release the lock.
cleanup() { unlock; }
trap cleanup EXIT
trap 'exit 130' INT TERM HUP
trap 'exit 141' PIPE

# True when the folder $1 is over a minute old.
old() { [ -n "$(find "$1" -maxdepth 0 -mmin +1 2>/dev/null)" ]; }

# A lock is free when its owner is gone; without a pid, when it is over a minute old.
lock_dead() {
	p=$(cat "$DIR/.lock/pid" 2>/dev/null) || p=''
	case $p in '' | *[!0-9]*) old "$DIR/.lock" ;; *) ! kill -0 "$p" 2>/dev/null ;; esac
}

# The second directory lets only one waiter remove a dead lock.
free_dead_lock() {
	mkdir -- "$DIR/.lock.break" 2>/dev/null || { ! old "$DIR/.lock.break" || rmdir -- "$DIR/.lock.break" 2>/dev/null || :; return 0; }
	if lock_dead; then
		rm -f -- "$DIR/.lock/pid"
		rmdir -- "$DIR/.lock" 2>/dev/null || :
	fi
	rmdir -- "$DIR/.lock.break" 2>/dev/null || :
}

# Take the lock folder; wait up to 30 seconds, free a dead lock.
lock() {
	mkdir -p -- "$DIR" || die "cannot create $DIR"
	n=0
	until mkdir -- "$DIR/.lock" 2>/dev/null; do
		[ ! -d "$DIR/.lock" ] || ! lock_dead || free_dead_lock
		n=$((n + 1))
		[ "$n" -lt 30 ] || die "locked: $DIR/.lock (remove it if no todo.sh runs)"
		sleep 1
	done
	LOCK=$DIR/.lock
	printf '%s\n' "$$" >"$LOCK/pid"
}

# Turn tabs and line breaks in $1 into spaces, so the text stays on one line.
clean() { printf '%s' "$1" | tr '\t\r\n' '   '; }

# resolve TASK [STEP]: the task id and step as given (the list numbers of the old page are gone).
resolve() {
	R_TASK=$1
	R_STEP=${2:-}
}

# check_task TASK: a task id is letters, digits, dots, dashes and underscores.
check_task() {
	case $1 in '' | [!A-Za-z0-9]* | *[!A-Za-z0-9._-]*) bad "bad task '$1'" ;; esac
}

# st ARGS: the task store. Its writes are one transaction each; it prints its own messages.
st() { python3 -I "$HERE/staffdb.py" "$@"; }

# lib_dir TASK: the folder of a librarian task; fails for any other task.
lib_dir() {
	case $1 in [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]-*) ;; *) return 1 ;; esac
	AIDE_DELIVERABLES_DIR=$ROOT sh "$LIB" path "$1" 2>/dev/null
}

# record TASK TEXT: also keep the event in the memory of a librarian task.
record() {
	lib_dir "$1" >/dev/null || return 0
	AIDE_DELIVERABLES_DIR=$ROOT sh "$LIB" note "$1" "$2" || printf 'todo: not recorded in the task memory\n' >&2
}

# assign TASK AGENT: give a task to an agent.
cmd_assign() {
	[ $# -eq 2 ] || bad "assign needs TASK AGENT"
	check_task "$1"
	case $2 in '' | *[!A-Za-z0-9._-]*) bad "bad agent '$2'" ;; esac
	lock
	st assign "$1" "$2" ''
	printf 'assigned %s to %s\n' "$1" "$2"
}

# load TASK --file FILE: store the workflow of a task.
cmd_load() {
	{ [ $# -eq 3 ] && [ "$2" = --file ]; } || bad "load needs TASK --file WORKFLOWFILE"
	check_task "$1"
	[ -f "$3" ] || die "no such file: $3"
	resolve "$1"
	set -- "$R_TASK" "$2" "$3"
	src=$(CDPATH='' cd -- "$(dirname -- "$3")" && pwd)/$(basename -- "$3")
	lock
	st load "$1" "$src"
	if ld=$(lib_dir "$1"); then
		[ "$(readlink -f "$src")" = "$(readlink -f "$ld/workflow.txt")" ] || cp -- "$src" "$ld/workflow.txt"
		record "$1" "todo load $src"
	fi
}

# report TASK STEP --note TEXT: record that the next step is done.
cmd_report() {
	evidence='' note=''
	[ $# -ge 2 ] || bad "report needs TASK STEP --note TEXT [--evidence PATH]"
	task=$1 step=$2
	shift 2
	while [ $# -gt 0 ]; do
		case $1 in
			--evidence) [ $# -ge 2 ] || bad "--evidence needs a path"; [ -e "$2" ] || die "no such evidence: $2"; evidence=$(clean "$2"); shift 2 ;;
			--note) [ $# -ge 2 ] || bad "--note needs TEXT"; note=$(clean "$2"); shift 2 ;;
			*) bad "unknown option $1" ;;
		esac
	done
	[ -n "$note" ] || bad "report needs --note TEXT (one line, at most 80 characters)"
	[ "${#note}" -le 80 ] || die "note is ${#note} characters; the limit is 80"
	resolve "$task" "$step"
	lock
	st report "$R_TASK" "$R_STEP" "$note" "$evidence"
	record "$R_TASK" "todo report $R_STEP: $note"
}

# decide TASK STEP VERDICT WHY: the assistant's ok or reject of a reported step.
decide() {
	resolve "$1" "$2"
	lock
	st decide "$R_TASK" "$R_STEP" "$3" "$4"
	record "$R_TASK" "todo $3 $R_STEP $4"
}

# launch TASK STEP --model MODEL --gate LINE: record a launch. Refused (exit 1) unless the gate line allows it and names MODEL.
cmd_launch() {
	{ [ $# -eq 6 ] && [ "$3" = --model ] && [ "$5" = --gate ]; } || bad "launch needs TASK STEP --model MODEL --gate LINE"
	resolve "$1" "$2"
	lock
	st launch "$R_TASK" "$R_STEP" "$4" "$(clean "$6")"
}

# status [TASK]: show the steps of one task or all.
cmd_status() {
	[ $# -le 1 ] || bad "status takes one TASK at most"
	if [ $# -eq 1 ]; then resolve "$1"; st status "$R_TASK"; else st status; fi
}

while [ $# -gt 0 ]; do
	case $1 in
		-h | --help) usage; exit 0 ;;
		--list) [ $# -ge 2 ] || bad "--list needs a value"; LIST=$2; shift 2 ;;
		*) break ;;
	esac
done
case $LIST in '' | -* | *[!a-z0-9-]*) bad "bad list '$LIST'" ;; esac
DIR=$ROOT/$LIST.d
[ $# -gt 0 ] || bad "no command"
cmd=$1
shift
case $cmd in
	assign) cmd_assign "$@" ;;
	load) cmd_load "$@" ;;
	report) cmd_report "$@" ;;
	ok) [ $# -eq 2 ] || bad "ok needs TASK STEP"; decide "$1" "$2" ok '' ;;
	reject)
		{ [ $# -eq 4 ] && [ "$3" = --why ] && [ -n "$4" ]; } || bad "reject needs TASK STEP --why TEXT"
		decide "$1" "$2" rejected "$(clean "$4")" ;;
	status) cmd_status "$@" ;;
	launch) cmd_launch "$@" ;;
	*) bad "unknown command $cmd" ;;
esac
