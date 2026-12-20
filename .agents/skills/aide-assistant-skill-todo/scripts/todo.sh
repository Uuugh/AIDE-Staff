#!/bin/sh
# shellcheck disable=SC2154 # the aide_ variables come from paths.sh
# todo.sh - track and gate the workflow steps of a task.
# Shell: POSIX sh. Needs: python3 (store and page), awk, sha256sum, mktemp; scribe.sh and opencode (page).
# The tasks live in the staff store (staffdb.py); the list and its focus stay in the list folder.
# Exit codes: 0 ok, 1 refused or runtime failure, 2 usage error.
set -eu
# shellcheck source=/dev/null
. "$(dirname -- "$0")/../../aide-core/scripts/paths.sh"

ROOT=$aide_deliverables
OPENCODE=${AIDE_OPENCODE_CMD:-opencode}
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
SCRIBE=$HERE/../../aide-core-skill-scribe/scripts/scribe.sh
LIB=$HERE/../../aide-core-skill-librarian/scripts/librarian.sh
LIST=staff-todo
LOCK=''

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
  page                                   rebuild the workflow blocks, render and publish
                                         (run by every change above too; AIDE_TODO_NO_PAGE=1 skips it)
  list [--open]                          show the top items, open and done
  list -L DEPTH [ID] [--open]            tree to DEPTH (1 = top items); below ID: DEPTH levels under it
  list ID [--open]                       show line ID and everything below
  next [COUNT]                           COUNT: the next COUNT open top items in list order, focused
                                         first. No COUNT: the focused items, else the first open one
  ack ID...                              done items only: file text, date and task records with the
                                         librarian, then remove them from the list
  import-list                            one time: the list file's rows go into the store (list_item)
  add TEXT [--section S]                 new item (default section: "In order")
  done N | reopen N | edit N TEXT        change one item
  focus N...                             mark items with the arrow; clears other items
  remove N --why TEXT                    delete an item; a copy goes to removed.log
N is a stable id: items are never renumbered, and a removed id is not used again.
The order of the lines in the list is the priority.
Lines below an item are numbered by position (5.2.1.1); A.. are the agents and skills.
focus, report, ok, reject, status and load accept these numbers. done and edit take items only.
A step in WORKFLOWFILE is a line with no indent: "1.1 Title", "2. Title" or "[ ] 1.2 Title".
A step line that ends in " [gate]" is a gate: the next report is refused until ok.
A file with no mark has no gate.
State: the staff store, \$AIDE_STATE_DIR/staff.db (tasks, steps, history); the list folder
$ROOT/$LIST.d holds the list file (written from the store), the focus and the page. Default list: staff-todo.
A TASK that is a librarian task id also keeps workflow.txt and its events in that folder.
Exit: 0 ok, 1 refused or runtime failure, 2 usage error.
USAGE
}

die() { printf 'todo: %s\n' "$*" >&2; exit 1; }
bad() { printf 'todo: %s\nTry: todo.sh --help\n' "$*" >&2; exit 2; }
unlock() { [ -z "$LOCK" ] || { rm -f -- "$LOCK/pid"; rmdir -- "$LOCK" 2>/dev/null || :; }; LOCK=''; }
cleanup() { unlock; }
trap cleanup EXIT
trap 'exit 130' INT TERM HUP
trap 'exit 141' PIPE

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

clean() { printf '%s' "$1" | tr '\t\r\n' '   '; }

# resolve TASK [STEP]: accept the dotted numbers of the page. Sets R_TASK and R_STEP.
resolve() {
	R_TASK=$1
	R_STEP=${2:-}
	case $1 in '' | *[!A-Za-z0-9._-]*) return 0 ;; esac
	r=$(python3 -I "$HERE/todo.py" resolve "$DIR/$LIST.md" "$DIR" "$@") || die "cannot read the list"
	R_TASK=${r%% *}
	R_STEP=${r#* }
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

cmd_assign() {
	[ $# -eq 2 ] || bad "assign needs TASK AGENT"
	check_task "$1"
	case $2 in '' | *[!A-Za-z0-9._-]*) bad "bad agent '$2'" ;; esac
	lock
	target=$(python3 -I "$HERE/todo.py" target "$DIR/$LIST.md" "$DIR" "$1")
	st assign "$1" "$2" "$target"
	printf 'assigned %s to %s\n' "$1" "$2"
}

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

cmd_status() {
	[ $# -le 1 ] || bad "status takes one TASK at most"
	if [ $# -eq 1 ]; then resolve "$1"; st status "$R_TASK"; else st status; fi
}

# cmd_item COMMAND [ARGS]: read or change the list items, under the lock.
cmd_item() {
	c=$1
	shift
	lock
	python3 -I "$HERE/todo.py" "$c" "$DIR/$LIST.md" "$DIR" "$@"
}

# ack ID...: file each done item with the librarian, then remove it and file its tasks.
cmd_ack() {
	[ $# -ge 1 ] || bad "ack needs ID..."
	md=$DIR/$LIST.md
	lock
	# Check every id before the first change.
	for n in "$@"; do
		python3 -I "$HERE/todo.py" ackshow "$md" "$DIR" "$n" >/dev/null || exit 1
	done
	seen=' '
	for n in "$@"; do
		case $seen in *" $n "*) continue ;; esac
		seen="$seen$n "
		text=$(python3 -I "$HERE/todo.py" ackshow "$md" "$DIR" "$n") || exit 1
		for t in $(st under "$n"); do
			text="$text

## Task $t

$(st dump "$t" | sed 's/^/    /')"
		done
		d=$(AIDE_DELIVERABLES_DIR=$ROOT sh "$LIB" new aide-assistant review "todo-ack-$n") || die "item $n not filed; it stays"
		id=${d##*/}
		id=${id%.d}
		printf '%s\n' "$text" | AIDE_DELIVERABLES_DIR=$ROOT sh "$LIB" write "$id" item.md >/dev/null ||
			die "item $n not filed; it stays"
		AIDE_DELIVERABLES_DIR=$ROOT sh "$LIB" close "$id" --result "acknowledged to-do item $n" >/dev/null ||
			die "item $n not filed; it stays"
		python3 -I "$HERE/todo.py" drop "$md" "$DIR" "$n" || die "item $n filed as $id but not removed"
		for t in $(st under "$n"); do st file "$t"; done
		printf 'acknowledged %s: filed as %s\n' "$n" "$id"
	done
	AIDE_DELIVERABLES_DIR=$ROOT sh "$LIB" index >/dev/null 2>&1 || printf 'todo: librarian index not updated\n' >&2
}

cmd_page() {
	[ $# -eq 0 ] || bad "page takes no argument"
	lock
	md=$DIR/$LIST.md
	[ -f "$DIR/artifact-id" ] || die "missing $DIR/artifact-id"
	stale_tasks=$(st stale | tr '\n' ' ')
	# shellcheck disable=SC2086 # the stale ids hold no spaces or globs
	python3 -I "$HERE/todo.py" render "$md" "$DIR" $stale_tasks || die "render failed"
	# The refresh script sits beside the page: scribe includes LIST.js in this page only.
	cp -- "$HERE/page-refresh.js" "$DIR/$LIST.js" || die "cannot write $DIR/$LIST.js"
	PANDOC=${PANDOC:-$(command -v pandoc || find /tmp/claude-0 -name pandoc -type f -perm -u+x 2>/dev/null | head -n 1)}
	export PANDOC
	AIDE_DELIVERABLES_DIR=$ROOT sh "$SCRIBE" format "$LIST" >/dev/null || die "format failed"
	AIDE_DELIVERABLES_DIR=$ROOT sh "$SCRIBE" publish "$LIST" >/dev/null || die "publish failed"
	id=$(cat "$DIR/artifact-id")
	body=$(python3 -I -c 'import json,sys;print(json.dumps({"files":{"index.html":open(sys.argv[1]).read()},"entry":"index.html"}))' "$DIR/publish/index.html")
	out=$("$OPENCODE" api patch "/api/experimental/artifacts/$id" -H "x-opencode-directory:$aide_root" --data "$body" 2>/dev/null) || die "page NOT updated"
	# A test stub (AIDE_OPENCODE_CMD) prints nothing; the real opencode returns the id.
	if [ -z "${AIDE_OPENCODE_CMD:-}" ]; then
		case $out in *"\"$id\""*) ;; *) die "page NOT updated" ;; esac
	fi
	printf 'page updated\n'
}

# dashboard: rebuild the store dashboard from the same store and update its artifact.
# A failure is one warning; it never stops the change. The artifact takes the generated HTML.
dashboard() {
	folder=$ROOT/store-dashboard.d
	script=${AIDE_DASHBOARD_PY:-/home/aide/projects/AIDE-Office/store/make-dashboard.py}
	dir=${AIDE_DASHBOARD_DIR:-/home/aide/staff}
	id=$(cat "$folder/artifact-id" 2>/dev/null) || id=''
	if [ -z "$id" ] || ! python3 -I "$script" "$folder" >/dev/null; then
		printf 'todo: dashboard not updated (no artifact id, or make-dashboard failed)\n' >&2
		return 0
	fi
	body=$(python3 -I -c 'import json,sys;print(json.dumps({"files":{"dashboard.html":open(sys.argv[1],encoding="utf-8").read()},"entry":"dashboard.html"}))' "$folder/dashboard.html") || body=''
	if [ -z "$body" ] || ! "$OPENCODE" api patch "/api/experimental/artifacts/$id" -H "x-opencode-directory:$dir" --data "$body" >/dev/null 2>&1; then
		printf 'todo: dashboard not updated; the artifact was not changed\n' >&2
		return 0
	fi
	printf 'dashboard updated\n'
}

# after_change: rebuild the page after a change to the list or a task. A child run takes
# its own lock, so the lock of this run is released first. A failure is one warning.
after_change() {
	unlock
	[ -z "${AIDE_TODO_NO_PAGE:-}" ] || return 0
	sh "$HERE/todo.sh" --list "$LIST" page || printf 'todo: page not updated; run page to retry\n' >&2
	dashboard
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
	page) cmd_page "$@" ;;
	import-list)
		[ $# -eq 0 ] || bad "import-list takes no argument"
		lock
		python3 -I "$HERE/todo.py" import-list "$DIR/$LIST.md" "$DIR" ;;
	list)
		[ $# -le 4 ] || bad "list takes [-L DEPTH] [ID] [--open]"
		cmd_item list "$@" ;;
	next)
		[ $# -le 1 ] || bad "next takes one COUNT at most"
		case ${1-1} in *[!0-9]* | '' | 0*) bad "bad count '$1'" ;; esac
		cmd_item next "$@" ;;
	ack) cmd_ack "$@" ;;
	add)
		if [ $# -eq 3 ] && [ "$2" = --section ]; then cmd_item add "$1" "$3"
		else [ $# -eq 1 ] || bad "add needs TEXT [--section S]"; cmd_item add "$1" "In order"; fi ;;
	done | reopen) [ $# -eq 1 ] || bad "$cmd needs N"; cmd_item "$cmd" "$1" ;;
	edit) [ $# -eq 2 ] || bad "edit needs N TEXT"; cmd_item edit "$@" ;;
	focus) [ $# -ge 1 ] || bad "focus needs N..."; cmd_item focus "$@" ;;
	remove)
		{ [ $# -eq 3 ] && [ "$2" = --why ] && [ -n "$3" ]; } || bad "remove needs N --why TEXT"
		cmd_item remove "$1" "$3" ;;
	*) bad "unknown command $cmd" ;;
esac
case $cmd in
	assign | load | report | ok | reject | ack | add | done | reopen | edit | focus | remove) after_change ;;
esac
