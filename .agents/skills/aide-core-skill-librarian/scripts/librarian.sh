#!/bin/sh
# shellcheck disable=SC2154 # the aide_ variables come from paths.sh
# librarian.sh - file the deliverables and working records of agent tasks.
# Shell: POSIX sh. Needs: awk, grep, sed, date, mktemp; python3 for edit; scribe.sh and pandoc for index.
# Exit codes: 0 ok, 1 refused or runtime failure, 2 usage error.
set -eu
# shellcheck source=/dev/null
. "$(dirname -- "$0")/../../aide-core/scripts/paths.sh"

HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
SCRIBE=$HERE/../../aide-core-skill-scribe/scripts/scribe.sh
ROOT=$aide_deliverables
VERBS='create change fix compare research review help'
DAY='[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]'
TAB=$(printf '\t')
TMP=''

usage() {
	cat <<EOF
Usage: librarian.sh COMMAND
  new AGENT VERB SUBJECT    make a task folder; print its path (the folder name without .d is the TASK)
  note TASK TEXT            append a timestamped note to memory.md
  run TASK -- CMD...        run CMD; save command, output and exit code under tests/
  write TASK NAME           save stdin as NAME; the old file goes to .versions/
  append TASK NAME          add stdin to the end of NAME
  edit TASK NAME --old S --new S  replace S; it must occur exactly once
                            NAME: relative path inside the task folder, no symlink
  close TASK --result TEXT  record the result and remove only tmp/
  find WORD                 folders and files of tasks that hold WORD
  list                      task, agent, date, result
  path TASK                 print the working folder of TASK
  index                     write and render the index page
VERB: $VERBS
AGENT, SUBJECT: lowercase letters, digits and hyphens.
Layout: ROOT/AGENT/DATE-VERB-SUBJECT.html and ROOT/AGENT/DATE-VERB-SUBJECT.d/
A helper uses the TASK of the owner, so it writes into the owner's folder.
ROOT: \$AIDE_DELIVERABLES_DIR, else the paths.sh default (now: $ROOT)
Text that looks like a secret is refused.
Exit: 0 ok, 1 refused or runtime failure (run: CMD failed), 2 usage error.
EOF
}

die() { printf 'librarian: %s\n' "$*" >&2; exit 1; }
bad() { printf 'librarian: %s\nTry: librarian.sh --help\n' "$*" >&2; exit 2; }
cleanup() { [ -z "$TMP" ] || rm -f -- "$TMP"; }
trap cleanup EXIT
trap 'exit 130' INT TERM

now() { date -u +%Y-%m-%dT%H:%M:%SZ; }
one_line() { printf '%s' "$1" | tr '\t\r\n' '   '; }
escape() { printf '%s' "$1" | sed 's/[[:punct:]]/\\&/g'; }
word() { case $2 in '' | -* | *- | *[!a-z0-9-]*) bad "bad $1 '$2'" ;; esac; }

# The patterns of commit.sh, split so that this file does not match itself.
has_secret() {
	q="'\""
	# shellcheck disable=SC2016
	grep -aEiq \
		-e 'BEGIN [A-Z ]*PRIV''ATE KEY' \
		-e 'gh[pousr]_[A-Za-z0-9]{16,}' \
		-e 'github_''pat_[A-Za-z0-9_]{16,}' \
		-e '(^|[^A-Za-z0-9])s''k-[A-Za-z0-9_-]{16,}' \
		-e '(^|[^A-Za-z0-9_])(pass''word|tok''en)[[:space:]]*=[[:space:]]*['"$q"']?[^[:space:]'"$q"'$({]{4,}'
}

refuse_secret() {
	! printf '%s\n' "$1" | has_secret || die "refused: the text looks like a secret (value not shown)"
}

# Set D (working folder) and ID from a TASK.
load_task() {
	# shellcheck disable=SC2254
	case $1 in $DAY-*) ;; *) die "no such task: $1" ;; esac
	case $1 in *[!a-z0-9-]*) die "no such task: $1" ;; esac
	ID=$1
	D=''
	for m in "$ROOT"/*/"$ID".d; do
		[ -f "$m/memory.md" ] || continue
		[ -z "$D" ] || die "task $ID exists twice: $D and $m"
		D=$m
	done
	[ -n "$D" ] || die "no such task: $ID"
}

remember() { printf -- '- %s %s\n' "$(now)" "$1" >>"$D/memory.md"; }

result_of() { sed -n 's/^- [^ ]* result: //p' "$1/memory.md" | tail -n 1; }

tasks() {
	# shellcheck disable=SC2231 # DAY is a glob
	for m in "$ROOT"/*/$DAY-*.d/memory.md; do
		[ -f "$m" ] || continue
		printf '%s\n' "${m%/memory.md}"
	done
}

cmd_new() {
	[ $# -eq 3 ] || bad "new needs AGENT VERB SUBJECT"
	word agent "$1"
	word verb "$2"
	case " $VERBS " in *" $2 "*) ;; *) bad "bad verb '$2' (use: $VERBS)" ;; esac
	word subject "$3"
	refuse_secret "$3"
	base=$(date +%F)-$2-$3
	mkdir -p -- "$ROOT/$1" || die "cannot create $ROOT/$1"
	name=$base
	n=1
	while :; do
		taken=0
		for e in "$ROOT"/*/"$name".d "$ROOT"/*/"$name".html; do
			[ ! -e "$e" ] || taken=1
		done
		if [ "$taken" = 0 ] && mkdir -- "$ROOT/$1/$name.d" 2>/dev/null; then break; fi
		n=$((n + 1))
		[ "$n" -lt 100 ] || die "cannot create $ROOT/$1/$base.d"
		name=$base-$n
	done
	D=$ROOT/$1/$name.d
	mkdir -- "$D/research" "$D/compare" "$D/tests" "$D/tmp"
	printf '# Memory of %s (append only)\n\n' "$name" >"$D/memory.md"
	remember "opened by $1"
	printf '%s\n' "$D"
}

cmd_note() {
	{ [ $# -eq 2 ] && [ -n "$2" ]; } || bad "note needs TASK TEXT"
	load_task "$1"
	refuse_secret "$2"
	remember "note: $(one_line "$2")"
}

cmd_run() {
	{ [ $# -ge 3 ] && [ "$2" = -- ]; } || bad "run needs TASK -- CMD..."
	load_task "$1"
	shift 2
	line=$(one_line "$*")
	refuse_secret "$line"
	TMP=$(mktemp) || die "mktemp failed"
	rc=0
	"$@" >"$TMP" 2>&1 || rc=$?
	cat -- "$TMP"
	stamp=$(date -u +%Y%m%dT%H%M%SZ)
	n=1
	mkdir -p -- "$D/tests"
	until log=$D/tests/$stamp-$n.log && (set -C; : >"$log") 2>/dev/null; do
		n=$((n + 1))
		[ "$n" -lt 1000 ] || die "cannot create a log in $D/tests"
	done
	{
		printf 'time: %s\ncommand: %s\nexit: %s\n--- output\n' "$(now)" "$line" "$rc"
		if has_secret <"$TMP"; then
			echo '(output withheld: it looks like it holds a secret)'
		else
			cat -- "$TMP"
		fi
	} >"$log"
	remember "run: tests/${log##*/} exit $rc: $line"
	printf 'librarian: exit %s, saved %s\n' "$rc" "$log" >&2
	[ "$rc" -eq 0 ] || exit 1
}

# Set F from NAME inside the task folder D. Refuses every way out of D.
file_in() {
	case $1 in '' | /* | */ | -* | *[[:cntrl:]]*) die "refused: bad name" ;; esac
	case /$1/ in *//* | */./* | */../*) die "refused: bad name: $1" ;; esac
	case $1 in memory.md | workflow.tsv | tests/* | .versions/*) die "refused: $1 is a record" ;; esac
	F=$D
	rest=$1/
	while [ -n "$rest" ]; do
		F=$F/${rest%%/*}
		rest=${rest#*/}
		[ ! -L "$F" ] || die "refused: symlink in name: $1"
	done
	if [ -e "$F" ]; then [ -f "$F" ] || die "refused: not a file: $1"; fi
}

read_stdin() {
	TMP=$(mktemp) || die "mktemp failed"
	cat >"$TMP" || die "cannot read stdin"
	! has_secret <"$TMP" || die "refused: the text looks like a secret (value not shown)"
}

# keep NAME: copy F to the next free name under .versions/.
keep() {
	[ ! -L "$D/.versions" ] || die "refused: .versions is a symlink"
	b=$D/.versions/$(printf '%s' "$1" | sed 's,/,%,g').$(date -u +%Y%m%dT%H%M%SZ)
	mkdir -p -- "$D/.versions"
	n=1
	while [ -e "$b-$n" ]; do n=$((n + 1)); done
	cp -- "$F" "$b-$n" || die "cannot keep the old version"
}

cmd_put() {
	op=$1
	shift
	[ $# -eq 2 ] || bad "$op needs TASK NAME, and the text on stdin"
	load_task "$1"
	file_in "$2"
	read_stdin
	mkdir -p -- "${F%/*}" || die "cannot create ${F%/*}"
	if [ "$op" = write ]; then
		[ ! -f "$F" ] || keep "$2"
		cat -- "$TMP" >"$F" || die "cannot write $F"
	else
		cat -- "$TMP" >>"$F" || die "cannot write $F"
	fi
	remember "$op: $2"
	printf '%s %s\n' "$op" "$F"
}

cmd_edit() {
	{ [ $# -eq 6 ] && [ "$3" = --old ] && [ "$5" = --new ] && [ -n "$4" ]; } || bad "edit needs TASK NAME --old S --new S"
	load_task "$1"
	file_in "$2"
	[ -f "$F" ] || die "no such file: $2"
	refuse_secret "$6"
	python3 -I -c '
import os, sys
path, old, new = map(os.fsencode, sys.argv[1:])
text = open(path, "rb").read()
i = text.find(old)
if i < 0 or text.find(old, i + 1) >= 0:
    sys.exit("librarian: refused: --old must match exactly once (%s)" % ("no match" if i < 0 else "several"))
open(path, "wb").write(text[:i] + new + text[i + len(old):])
' "$F" "$4" "$6" || exit 1
	remember "edit: $2"
	printf 'edit %s\n' "$F"
}

cmd_close() {
	{ [ $# -eq 3 ] && [ "$2" = --result ] && [ -n "$3" ]; } || bad "close needs TASK --result TEXT"
	load_task "$1"
	refuse_secret "$3"
	[ -z "$(result_of "$D")" ] || die "task $ID is already closed"
	text=$(one_line "$3")
	[ -f "$D/$ID.md" ] ||
		printf '<!-- kind: default -->\n\n# %s\n\nResult: %s\n' "$ID" "$(escape "$text")" >"$D/$ID.md"
	remember "result: $text"
	rm -rf -- "$D/tmp"
	printf 'closed %s\n' "$ID"
}

cmd_find() {
	{ [ $# -eq 1 ] && [ -n "$1" ]; } || bad "find needs WORD"
	w=$1
	out=$(tasks | while IFS= read -r d; do
		printf '%s\n' "${d##*/}" | grep -qiF -e "$w" && printf '%s\n' "$d"
		set -- "$d"
		[ ! -f "${d%.d}.html" ] || set -- "$d" "${d%.d}.html"
		find "$@" \( -name tmp -o -name publish -o -name .versions \) -prune -o -type f -exec grep -ilF -e "$w" {} + || :
	done)
	[ -n "$out" ] || return 1
	printf '%s\n' "$out"
}

cmd_list() {
	[ $# -eq 0 ] || bad "list takes no argument"
	tasks | while IFS= read -r d; do
		id=${d##*/}
		id=${id%.d}
		a=${d%/*}
		r=$(result_of "$d")
		printf '%s\t%s\t%.10s\t%s\n' "$id" "${a##*/}" "$id" "${r:-(open)}"
	done
}

cmd_index() {
	[ $# -eq 0 ] || bad "index takes no argument"
	mkdir -p -- "$ROOT/librarian-index.d" || die "cannot create the index folder"
	{
		printf '<!-- kind: default -->\n\n# Task index\n\n| Task | Agent | Date | Result |\n|---|---|---|---|\n'
		cmd_list | while IFS=$TAB read -r id agent day result; do
			link=$agent/$id.html
			[ -f "$ROOT/$link" ] || link=$agent/$id.d/memory.md
			printf '| [%s](%s) | %s | %s | %s |\n' "$id" "$link" "$agent" "$day" "$(escape "$result")"
		done
	} >"$ROOT/librarian-index.d/librarian-index.md"
	AIDE_DELIVERABLES_DIR=$ROOT sh "$SCRIBE" format librarian-index
}

[ $# -ge 1 ] || bad "no command"
cmd=$1
shift
case $cmd in
	-h | --help) usage ;;
	new) cmd_new "$@" ;;
	note) cmd_note "$@" ;;
	run) cmd_run "$@" ;;
	close) cmd_close "$@" ;;
	write | append) cmd_put "$cmd" "$@" ;;
	edit) cmd_edit "$@" ;;
	find) cmd_find "$@" ;;
	list) cmd_list "$@" ;;
	path)
		[ $# -eq 1 ] || bad "path needs TASK"
		load_task "$1"
		printf '%s\n' "$D" ;;
	index) cmd_index "$@" ;;
	*) bad "unknown command $cmd" ;;
esac
