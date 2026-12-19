#!/bin/sh
# shellcheck disable=SC2154 # the aide_ variables come from paths.sh
# todo.sh - track and gate the workflow steps of a task.
# Shell: POSIX sh. Needs: awk, sha256sum, mktemp, python3 (page); scribe.sh and opencode (page).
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
TAB=$(printf '\t')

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
  page                                   rebuild the workflow blocks, render and publish
                                         (run by every change above too; AIDE_TODO_NO_PAGE=1 skips it)
  list [--open]                          show the top items, open and done
  list -L DEPTH [ID] [--open]            tree to DEPTH (1 = top items); below ID: DEPTH levels under it
  list ID [--open]                       show line ID and everything below
  next [COUNT]                           COUNT: the next COUNT open top items in list order, focused
                                         first. No COUNT: the focused items, else the first open one
  ack ID...                              done items only: file text, date and task records with the
                                         librarian, then remove them from the list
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
State: $ROOT/$LIST.d/tasks. Default list: staff-todo.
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
	[ -f "$DIR/$LIST.md" ] || return 0
	case $1 in '' | *[!A-Za-z0-9._-]*) return 0 ;; esac
	r=$(python3 -I "$HERE/todo.py" resolve "$DIR/$LIST.md" "$DIR" "$@") || die "cannot read the list"
	R_TASK=${r%% *}
	R_STEP=${r#* }
}

task_dir() {
	case $1 in '' | [!A-Za-z0-9]* | *[!A-Za-z0-9._-]*) bad "bad task '$1'" ;; esac
	T=$DIR/tasks/$1
}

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

need_task() { [ -f "$T/agent" ] || die "no such task; run assign first"; }
need_workflow() { need_task; [ -f "$T/steps" ] || die "no workflow loaded; run load first"; }

sha() { sha256sum <"$1" | cut -d' ' -f1; }

stale() {
	src=$(cat "$T/source")
	[ ! -f "$src" ] || [ "$(sha "$src")" != "$(cat "$T/sha")" ]
}

warn_stale() {
	! stale || printf 'todo: STALE: the workflow file changed since load: %s\n' "$(cat "$T/source")" >&2
}

# state_of STEP: print "status<TAB>info" (status: open, waiting, ok, rejected).
state_of() {
	S=$1 awk -F'\t' '$1 == ENVIRON["S"] { print $2 "\t" $4 "\t" $5; f = 1 } END { if (!f) print "open\t" }' "$T/state"
}

# note_of STEP: the one-line note of a step, empty if none.
note_of() {
	S=$1 awk -F'\t' '$1 == ENVIRON["S"] { print $5 }' "$T/state"
}

# set_state STEP STATUS INFO NOTE: the title column lets load keep unchanged steps.
set_state() {
	S=$1 V=$2 I=$3 N=$4 awk -F'\t' '
		FNR == NR { if ($1 == ENVIRON["S"]) title = $2; next }
		$1 != ENVIRON["S"] { print }
		END { print ENVIRON["S"] "\t" ENVIRON["V"] "\t" title "\t" ENVIRON["I"] "\t" ENVIRON["N"] }
	' "$T/steps" "$T/state" >"$T/state.new"
	mv -- "$T/state.new" "$T/state"
}

has_step() { S=$1 awk -F'\t' '$1 == ENVIRON["S"] { f = 1 } END { exit !f }' "$T/steps"; }

# A task loaded before gate marks has no gates file: every step stays gated until load.
is_gate() { [ ! -f "$T/gates" ] || grep -qxF -e "$1" "$T/gates"; }

next_step() {
	awk -F'\t' 'FILENAME == ARGV[1] { if ($2 == "ok") done[$1] = 1; next }
		!($1 in done) { print $1; exit }' "$T/state" "$T/steps"
}

cmd_assign() {
	[ $# -eq 2 ] || bad "assign needs TASK AGENT"
	task_dir "$1"
	case $2 in '' | *[!A-Za-z0-9._-]*) bad "bad agent '$2'" ;; esac
	lock
	if [ -f "$T/agent" ]; then
		[ "$(cat "$T/agent")" = "$2" ] || die "task $1 belongs to $(cat "$T/agent")"
	else
		mkdir -p -- "$T"
		printf '%s\n' "$2" >"$T/agent"
		[ ! -f "$DIR/$LIST.md" ] ||
			python3 -I "$HERE/todo.py" target "$DIR/$LIST.md" "$DIR" "$1" >"$T/target"
	fi
	printf 'assigned %s to %s\n' "$1" "$2"
}

cmd_load() {
	{ [ $# -eq 3 ] && [ "$2" = --file ]; } || bad "load needs TASK --file WORKFLOWFILE"
	task_dir "$1"
	[ -f "$3" ] || die "no such file: $3"
	resolve "$1"
	set -- "$R_TASK" "$2" "$3"
	src=$(CDPATH='' cd -- "$(dirname -- "$3")" && pwd)/$(basename -- "$3")
	lock
	need_task
	cp -- "$src" "$T/workflow.new"
	: >"$T/gates.new"
	GATES=$T/gates.new awk '{
		sub(/\r$/, ""); gsub(/\t/, " "); sub(/^\[[ xX]\] /, "")
		if (match($0, /^[0-9]+(\.[0-9]+)+[.)]? +/) || match($0, /^[0-9]+[.)] +/)) {
			id = substr($0, 1, RLENGTH); title = substr($0, RLENGTH + 1)
			sub(/ +$/, "", id); sub(/[.)]$/, "", id)
			if (seen[id]++) { print "todo: step id twice: " id > "/dev/stderr"; bad = 1 }
			sub(/ +$/, "", title)
			if (sub(/ +\[gate\]$/, "", title)) print id > ENVIRON["GATES"]
			print id "\t" title
		}
	} END { exit bad }' "$T/workflow.new" >"$T/steps.new" || die "workflow not loaded"
	[ -s "$T/steps.new" ] || die "no step lines in $src (see --help)"
	touch "$T/state"
	awk -F'\t' 'FILENAME == ARGV[1] { t[$1] = $2; next } ($1 in t) && t[$1] == $3' \
		"$T/steps.new" "$T/state" >"$T/state.new"
	mv -- "$T/state.new" "$T/state"
	mv -- "$T/steps.new" "$T/steps"
	mv -- "$T/gates.new" "$T/gates"
	sha "$T/workflow.new" >"$T/sha"
	mv -- "$T/workflow.new" "$T/workflow"
	printf '%s\n' "$src" >"$T/source"
	if ld=$(lib_dir "$1"); then
		[ "$(readlink -f "$src")" = "$(readlink -f "$ld/workflow.txt")" ] || cp -- "$T/workflow" "$ld/workflow.txt"
		record "$1" "todo load $src"
	fi
	tr '\t' ' ' <"$T/steps"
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
	set -- "$task" "$step"
	resolve "$1" "$2"
	set -- "$R_TASK" "$R_STEP"
	task_dir "$1"
	lock
	need_workflow
	has_step "$2" || die "no step $2 in task $1"
	next=$(next_step)
	[ -n "$next" ] || die "all steps of task $1 are approved"
	if [ "$2" != "$next" ]; then
		cur=$(state_of "$next")
		[ "${cur%%"$TAB"*}" != waiting ] || die "refused: next step is $next, and it needs the assistant's ok first"
		die "refused: next step is $next"
	fi
	cur=$(state_of "$2")
	[ "${cur%%"$TAB"*}" != waiting ] || die "refused: step $2 already waits for the assistant's ok"
	v=ok
	! is_gate "$2" || v=waiting
	set_state "$2" "$v" "$evidence" "$note"
	record "$1" "todo report $2: $note"
	warn_stale
	if [ "$v" = waiting ]; then
		printf 'reported %s %s: stop and wait for ok\n' "$1" "$2"
	else
		printf 'done %s %s: continue\n' "$1" "$2"
	fi
}

decide() {
	resolve "$1" "$2"
	set -- "$R_TASK" "$R_STEP" "$3" "$4"
	task_dir "$1"
	lock
	need_workflow
	has_step "$2" || die "no step $2 in task $1"
	cur=$(state_of "$2")
	[ "${cur%%"$TAB"*}" = waiting ] || die "refused: step $2 is not waiting (${cur%%"$TAB"*})"
	if [ "$3" = ok ]; then keep=$(note_of "$2"); else keep=''; fi
	set_state "$2" "$3" "$4" "$keep"
	record "$1" "todo $3 $2 $4"
	warn_stale
	printf '%s %s %s\n' "$3" "$1" "$2"
}

cmd_status() {
	[ $# -le 1 ] || bad "status takes one TASK at most"
	if [ $# -eq 1 ]; then resolve "$1"; set -- "$R_TASK"; task_dir "$1"; need_task; set -- "$T"; else set -- "$DIR"/tasks/*; fi
	for T in "$@"; do
		[ -f "$T/agent" ] || continue
		if [ ! -f "$T/steps" ]; then
			printf '%s %s: no workflow loaded\n' "${T##*/}" "$(cat "$T/agent")"
			continue
		fi
		flag=''
		! stale || flag=' STALE'
		printf '%s %s%s\n' "${T##*/}" "$(cat "$T/agent")" "$flag"
		awk -F'\t' 'FILENAME == ARGV[1] { s[$1] = $2; i[$1] = $4; n[$1] = $5; next }
			{ v = ($1 in s) ? s[$1] : "open"
			  printf "  [%s] %s %s%s\n", v == "ok" ? "x" : " ", $1, $2,
			    v == "waiting" ? " (waiting for ok: " i[$1] ")" : v == "rejected" ? " (rejected: " i[$1] ")" : (v == "ok" || v == "waiting") && n[$1] != "" ? " - " n[$1] : "" }' \
			"$T/state" "$T/steps"
	done
}

# cmd_item COMMAND [ARGS]: read or change the list items, under the lock.
cmd_item() {
	md=$DIR/$LIST.md
	[ -f "$md" ] || die "missing list: $md"
	c=$1
	shift
	lock
	python3 -I "$HERE/todo.py" "$c" "$md" "$DIR" "$@"
}

# ack ID...: file each done item with the librarian, then remove it and its task state.
cmd_ack() {
	[ $# -ge 1 ] || bad "ack needs ID..."
	md=$DIR/$LIST.md
	[ -f "$md" ] || die "missing list: $md"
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
		for T in "$DIR/tasks/$n" "$DIR/tasks/$n".*; do
			[ -d "$T" ] || continue
			text="$text

## Task ${T##*/}"
			for f in "$T"/*; do
				[ -f "$f" ] || continue
				text="$text

### ${f##*/}

$(sed 's/^/    /' "$f")"
			done
		done
		d=$(AIDE_DELIVERABLES_DIR=$ROOT sh "$LIB" new aide-assistant review "todo-ack-$n") || die "item $n not filed; it stays"
		id=${d##*/}
		id=${id%.d}
		printf '%s\n' "$text" | AIDE_DELIVERABLES_DIR=$ROOT sh "$LIB" write "$id" item.md >/dev/null ||
			die "item $n not filed; it stays"
		AIDE_DELIVERABLES_DIR=$ROOT sh "$LIB" close "$id" --result "acknowledged to-do item $n" >/dev/null ||
			die "item $n not filed; it stays"
		python3 -I "$HERE/todo.py" drop "$md" "$DIR" "$n" || die "item $n filed as $id but not removed"
		rm -rf -- "$DIR/tasks/$n" "$DIR/tasks/$n".*
		printf 'acknowledged %s: filed as %s\n' "$n" "$id"
	done
	AIDE_DELIVERABLES_DIR=$ROOT sh "$LIB" index >/dev/null 2>&1 || printf 'todo: librarian index not updated\n' >&2
}

cmd_page() {
	[ $# -eq 0 ] || bad "page takes no argument"
	lock
	md=$DIR/$LIST.md
	[ -f "$md" ] || die "missing list: $md"
	[ -f "$DIR/artifact-id" ] || die "missing $DIR/artifact-id"
	stale_tasks=''
	for T in "$DIR"/tasks/*; do
		[ -f "$T/steps" ] || continue
		! stale || stale_tasks="$stale_tasks ${T##*/}"
	done
	# shellcheck disable=SC2086 # task ids hold no spaces or globs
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

# after_change: rebuild the page after a change to the list or a task. A child run takes
# its own lock, so the lock of this run is released first. A failure is one warning.
after_change() {
	unlock
	[ -z "${AIDE_TODO_NO_PAGE:-}" ] || return 0
	sh "$HERE/todo.sh" --list "$LIST" page || printf 'todo: page not updated; run page to retry\n' >&2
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
	page) cmd_page "$@" ;;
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
