#!/bin/sh
# shellcheck disable=SC2154 # the aide_ variables come from paths.sh
# scribe.sh - keep markdown in topic folders, lint it and render it with pandoc.
# Shell: POSIX sh. Needs: pandoc (with Lua), awk, mktemp, mv, date, tr.
# Exit codes: 0 ok, 1 runtime failure or lint errors, 2 usage error.
set -eu
# shellcheck source=/dev/null
. "$(dirname -- "$0")/../../aide-core/scripts/paths.sh"

HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
TPL="$HERE/../templates"
ROOT=$aide_deliverables
PANDOC=${PANDOC:-pandoc}
WORK=''
# Markdown dialect. Off on purpose: metadata blocks, TeX, raw attributes, native HTML
# elements, citations, math and smart quotes.
READER=markdown-yaml_metadata_block-pandoc_title_block-raw_tex-raw_attribute-latex_macros
READER=$READER-native_divs-native_spans-markdown_in_html_blocks-citations-tex_math_dollars-smart-implicit_figures

usage() {
	cat <<USAGE
Usage: scribe.sh COMMAND [ARGS]
  new TOPIC --as KIND [--title T] [--agent A]
                                   write the skeleton md; print its path. A new TOPIC gets a
                                   librarian folder of agent A (default: $AIDE_AGENT, else
                                   aide-assistant). Later TOPIC = the file name without .md.
  new --task FOLDER --as KIND [--title T] [--tier T] [--model M]
                                   write FOLDER/TASK.md into an existing librarian task folder.
                                   Kind research: fills tier, model, calls and Sources from
                                   FOLDER/research/budget.txt and sources.tsv. TOPIC = TASK
  sources TOPIC                    refresh calls, source count and Sources table from research/
  format TOPIC                     render ROOT/TOPIC.html (never edits the md)
  publish TOPIC                    copy the page to ROOT/TOPIC.d/publish/index.html
  lint TOPIC                       check the md against its kind; exit 1 on any error
  list                             topics, kinds and pages
  kinds                            available kinds
  --help                           this text
TOPIC: lowercase letters, digits and hyphens. KIND: see "kinds".
ROOT: \$AIDE_DELIVERABLES_DIR, else the paths.sh default (now: $ROOT)
pandoc: \$PANDOC, else "pandoc" on PATH.
Exit: 0 ok, 1 runtime failure or lint errors, 2 usage error.
USAGE
}

die() { printf 'scribe: %s\n' "$*" >&2; exit 1; }
bad() { printf 'scribe: %s\nTry: scribe.sh --help\n' "$*" >&2; exit 2; }
cleanup() { [ -z "$WORK" ] || rm -rf -- "$WORK"; }

workdir() {
	WORK=$(mktemp -d "${TMPDIR:-/tmp}/scribe.XXXXXX") || die "mktemp failed"
	trap cleanup EXIT
	trap 'exit 130' INT TERM
}

valid_word() { case $1 in '' | -* | *- | *[!a-z0-9-]*) return 1 ;; esac; }

check_topic() { valid_word "$1" || bad "bad topic '$1' (use lowercase letters, digits, hyphens)"; }

# kind_exists NAME: a skeleton or a CSS file of that name is in the folder of its kind.
kind_exists() {
	valid_word "$1" || return 1
	[ -f "$TPL/${1%%-*}/$1.md" ] || [ -f "$TPL/${1%%-*}/$1.css" ]
}

kinds_list() {
	for f in "$TPL"/*/*.md "$TPL"/*/*.css; do
		[ -f "$f" ] || continue
		dir=${f%/*}
		b=${f##*/}
		b=${b%.*}
		# Only files named after their folder are kinds; the rest are shared pieces.
		if [ "${b%%-*}" = "${dir##*/}" ]; then printf '%s\n' "$b"; fi
	done | sort -u
}

# skeleton KIND: the most specific skeleton in the chain default -> kind -> kind-detail.
skeleton() {
	k=${1%%-*}
	for f in "$TPL/$k/$1.md" "$TPL/$k/$k.md" "$TPL/default/default.md"; do
		if [ -f "$f" ]; then printf '%s\n' "$f"; return 0; fi
	done
	die "no skeleton for kind $1"
}

# expand FILE: replace each "{{> name}}" line with templates/default/name.md.
expand() {
	SC_DIR="$TPL/default" awk '
		/^\{\{> [a-z0-9-]+\}\}$/ {
			f = ENVIRON["SC_DIR"] "/" substr($0, 5, length($0) - 6) ".md"
			n = 0
			while ((getline l < f) > 0) { print l; n++ }
			close(f)
			if (!n) { print "scribe: missing piece " f > "/dev/stderr"; exit 1 }
			next
		}
		{ print }' "$1"
}

# base_of TOPIC: the folder that holds TOPIC.d: ROOT/AGENT for a librarian task, else ROOT.
base_of() {
	case $1 in
		[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]-*)
			if d=$(AIDE_DELIVERABLES_DIR=$ROOT sh "$HERE/../../aide-core-skill-librarian/scripts/librarian.sh" path "$1" 2>/dev/null); then
				printf '%s\n' "${d%/*}"
				return 0
			fi ;;
	esac
	printf '%s\n' "$ROOT"
}

source_of() {
	check_topic "$1"
	BASE=$(base_of "$1")
	SRC="$BASE/$1.d/$1.md"
	[ -f "$SRC" ] || die "missing source: $SRC"
}

# kind_of FILE: set KIND from line 1, or return 1.
kind_of() {
	KIND=$(awk 'NR == 1 { sub(/\r$/, ""); if ($0 ~ /^<!-- kind: [a-z0-9-]+ -->$/) print $3; exit }' "$1")
	[ -n "$KIND" ]
}

need_pandoc() {
	command -v "$PANDOC" >/dev/null 2>&1 ||
		die "pandoc not found ('$PANDOC'). Install pandoc or set PANDOC to its path. scribe does not install it."
}

# run_pandoc INPUT ARGS...: the reader and filters that format and lint share.
run_pandoc() {
	in=$1
	shift
	case ${KIND%%-*} in
		help | howto) set -- --lua-filter="$HERE/steps.lua" "$@" ;;
	esac
	"$PANDOC" --sandbox -f "$READER" -t html5 "$@" --lua-filter="$HERE/safe.lua" -- "$in"
}

sources_table() {
	printf '| ID | Tier | Title | Date | URL |\n|---|---|---|---|---|\n'
	[ ! -s "$1" ] || awk -F '\t' '{
		t = $4; gsub(/\|/, "/", t); if (t == "") t = "-"
		d = $5; if (d == "") d = "-"
		printf "| %s | %s | %s | %s | %s |\n", $1, $3, t, d, $2
	}' "$1"
}

# run_facts DIR: set CALLS and NSRC and write $WORK/src from DIR/research.
run_facts() {
	CALLS='n/a' NSRC=0
	if [ -f "$1/research/budget.txt" ]; then
		CALLS=$(awk -F= '$1 == "used" { u = $2 } $1 == "max" { m = $2 } END { print u " of " m }' "$1/research/budget.txt")
	fi
	[ ! -f "$1/research/sources.tsv" ] || NSRC=$(awk 'END { print NR }' "$1/research/sources.tsv")
	sources_table "$1/research/sources.tsv" >"$WORK/src"
}

cmd_sources() {
	[ $# -eq 1 ] || bad "sources needs exactly one TOPIC"
	source_of "$1"
	grep -qx '<!-- sources:end -->' "$SRC" || die "no sources:begin/end markers in $SRC"
	workdir
	run_facts "$BASE/$1.d"
	SC_SRC="$WORK/src" SC_CALLS=$CALLS SC_N=$NSRC awk '
		/^## / { body = 1 }
		$0 == "<!-- sources:begin -->" { print; while ((getline l < ENVIRON["SC_SRC"]) > 0) print l; skip = 1; next }
		$0 == "<!-- sources:end -->" { skip = 0 }
		skip { next }
		!body && /^- Calls used: / { print "- Calls used: " ENVIRON["SC_CALLS"]; next }
		!body && /^- Sources: / { print "- Sources: " ENVIRON["SC_N"]; next }
		{ print }' "$SRC" >"$WORK/md" || die "cannot refresh the sources"
	cp -- "$WORK/md" "$SRC" || die "cannot write $SRC"
	printf '%s\n' "$SRC"
}

cmd_new() {
	topic='' kind='' title='' agent=${AIDE_AGENT:-aide-assistant} task='' tier='' model=''
	while [ $# -gt 0 ]; do
		case $1 in
			--as) [ $# -ge 2 ] || bad "--as needs a value"; kind=$2; shift 2 ;;
			--as=*) kind=${1#--as=}; shift ;;
			--agent) [ $# -ge 2 ] || bad "--agent needs a value"; agent=$2; shift 2 ;;
			--title) [ $# -ge 2 ] || bad "--title needs a value"; title=$2; shift 2 ;;
			--title=*) title=${1#--title=}; shift ;;
			--task) [ $# -ge 2 ] || bad "--task needs a value"; task=$2; shift 2 ;;
			--tier) [ $# -ge 2 ] || bad "--tier needs a value"; tier=$2; shift 2 ;;
			--model) [ $# -ge 2 ] || bad "--model needs a value"; model=$2; shift 2 ;;
			-*) bad "unknown option $1" ;;
			*) [ -z "$topic" ] || bad "unexpected argument $1"; topic=$1; shift ;;
		esac
	done
	if [ -n "$task" ]; then
		[ -z "$topic" ] || bad "--task names the document; give no TOPIC"
		task=${task%/}
		[ -f "$task/memory.md" ] || die "not a librarian task folder: $task"
		topic=${task##*/}
		topic=${topic%.d}
		case $topic in [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]-*) ;; *) die "not a librarian task folder: $task" ;; esac
	fi
	[ -n "$topic" ] || bad "new needs TOPIC or --task"
	[ -n "$kind" ] || bad "new needs --as KIND"
	check_topic "$topic"
	if ! kind_exists "$kind"; then
		printf 'scribe: unknown kind %s. Available kinds:\n' "'$kind'" >&2
		kinds_list >&2
		exit 2
	fi
	[ -n "$title" ] || title=$(printf '%s' "$topic" | tr '-' ' ')
	base=$(base_of "$topic")
	same=0
	if [ -d "$task" ] && [ -d "$base/$topic.d" ] &&
		[ "$(cd "$task" && pwd -P)" = "$(cd "$base/$topic.d" && pwd -P)" ]; then same=1; fi
	if [ -n "$task" ] && [ "$same" -eq 0 ]; then
		die "$task is not a task folder under $ROOT"
	fi
	# A new topic (no task, no flat folder) gets its folder from the librarian.
	if [ "$base" = "$ROOT" ] && [ ! -d "$ROOT/$topic.d" ]; then
		case ${kind%%-*} in help | research) verb=${kind%%-*} ;; *) verb=create ;; esac
		d=$(AIDE_DELIVERABLES_DIR=$ROOT sh "$HERE/../../aide-core-skill-librarian/scripts/librarian.sh" new "$agent" "$verb" "$topic") ||
			die "the librarian gave no folder"
		base=${d%/*}
		topic=${d##*/}
		topic=${topic%.d}
	fi
	dir="$base/$topic.d"
	md="$dir/$topic.md"
	[ ! -e "$md" ] || die "already exists: $md"
	mkdir -p -- "$dir" || die "cannot create $dir"
	workdir
	expand "$(skeleton "$kind")" >"$WORK/skel" || die "cannot expand the skeleton"
	calls='TODO: calls' count='TODO: count' src=''
	if [ -n "$task" ]; then
		run_facts "$dir"
		calls=$CALLS count=$NSRC src="$WORK/src"
		tier=${tier:-n/a} model=${model:-n/a}
	fi
	{
		printf '<!-- kind: %s -->\n' "$kind"
		SC_TITLE=$(printf '%s' "$title" | tr '\r\n' '  ') SC_DATE=$(date +%F) \
		SC_TIER=${tier:-TODO: tier} SC_MODEL=${model:-TODO: model} SC_CALLS=$calls SC_N=$count SC_SRC=$src awk '
			function subst(s, key, val,    o, i) {
				o = ""
				while ((i = index(s, key)) > 0) { o = o substr(s, 1, i - 1) val; s = substr(s, i + length(key)) }
				return o s
			}
			$0 == "{{SOURCES}}" && ENVIRON["SC_SRC"] != "" { while ((getline l < ENVIRON["SC_SRC"]) > 0) print l; next }
			$0 == "{{SOURCES}}" { print "| ID | Tier | Title | Date | URL |"; print "|---|---|---|---|---|"; print "| TODO: S1 | | | | |"; next }
			{
				s = $0
				s = subst(s, "{{DATE}}", ENVIRON["SC_DATE"])
				s = subst(s, "{{TIER}}", ENVIRON["SC_TIER"]); s = subst(s, "{{MODEL}}", ENVIRON["SC_MODEL"])
				s = subst(s, "{{CALLS}}", ENVIRON["SC_CALLS"]); s = subst(s, "{{NSOURCES}}", ENVIRON["SC_N"])
				print subst(s, "{{TITLE}}", ENVIRON["SC_TITLE"])
			}' "$WORK/skel"
	} >"$WORK/md" || die "cannot fill the skeleton"
	cp -- "$WORK/md" "$md" || die "cannot write $md"
	printf '%s\n' "$md"
}

cmd_format() {
	[ $# -eq 1 ] || bad "format needs exactly one TOPIC"
	source_of "$1"
	kind_of "$SRC" || die "line 1 of $SRC must be '<!-- kind: NAME -->'"
	kind_exists "$KIND" || die "unknown kind '$KIND' on line 1 of $SRC"
	need_pandoc
	workdir
	k=${KIND%%-*}
	d="$BASE/$1.d"
	printf '<style>\n' >"$WORK/head"
	prev=''
	for f in "$TPL/default/default.css" "$TPL/$k/$k.css" "$TPL/$k/$KIND.css" "$d/$1.css"; do
		# For a kind without a detail, the kind CSS and the detail CSS are one file.
		if [ -f "$f" ] && [ "$f" != "$prev" ]; then
			! grep -qi '</style' "$f" || die "'</style' is not allowed in $f"
			cat -- "$f" >>"$WORK/head"
		fi
		prev=$f
	done
	printf '</style>\n' >>"$WORK/head"
	set -- "$1" --standalone --template="$TPL/default/page.html" --toc --toc-depth=3 \
		--include-in-header="$WORK/head" -M "kind=$KIND" -M "date=$(date +%F)" \
		-M "deftitle=$1" --output="$WORK/page.html"
	topic=$1
	shift
	: >"$WORK/js"
	# default.js first, for every kind. For kind default the kind script is the same file: skip it.
	seen=''
	for f in "$TPL/default/default.js" "$TPL/$k/$k.js" "$d/$topic.js"; do
		[ -f "$f" ] || continue
		[ "$f" != "$seen" ] || continue
		seen=$f
		! grep -qi '</script' "$f" || die "'</script' is not allowed in $f"
		{ printf '<script>\n'; cat -- "$f"; printf '\n</script>\n'; } >>"$WORK/js"
	done
	[ ! -s "$WORK/js" ] || set -- "$@" --include-after-body="$WORK/js"
	if "$PANDOC" --help | grep -q -- '--syntax-highlighting'; then
		set -- "$@" --syntax-highlighting=none
	else
		set -- "$@" --no-highlight
	fi
	run_pandoc "$SRC" "$@" || die "pandoc failed"
	out="$BASE/$topic.html"
	[ ! -d "$out" ] || die "$out is a directory"
	cp -- "$WORK/page.html" "$out.part" || die "cannot write $out"
	mv -- "$out.part" "$out" || die "cannot write $out"
	printf '%s\n' "$out"
}

# lint_source FILE SKELETON KIND SOURCES: checks on the markdown text itself.
lint_source() {
	SC_SKEL=$2 SC_KIND=${3%%-*} SC_SOURCES=$4 awk -f "$HERE/lint.awk" "$1"
}

cmd_lint() {
	[ $# -eq 1 ] || bad "lint needs exactly one TOPIC"
	source_of "$1"
	if ! kind_of "$SRC"; then
		printf "line 1: KIND line 1 must be '<!-- kind: NAME -->'\nproblems=1\n"
		exit 1
	fi
	if ! kind_exists "$KIND"; then
		printf "line 1: KIND unknown kind %s\nproblems=1\n" "$KIND"
		exit 1
	fi
	need_pandoc
	workdir
	expand "$(skeleton "$KIND")" >"$WORK/skel" || die "cannot expand the skeleton"
	sources="$BASE/$1.d/research/sources.tsv"
	[ -f "$sources" ] || sources="$BASE/$1.d/sources.tsv"
	[ -f "$sources" ] || sources=''
	lint_source "$SRC" "$WORK/skel" "$KIND" "$sources" >"$WORK/found" || die "lint failed to run"
	SCRIBE_REPORT="$WORK/ast" run_pandoc "$SRC" --output="$WORK/discard" || die "pandoc failed"
	cat -- "$WORK/ast" >>"$WORK/found"
	# A research run has a budget; without its sources no citation could be checked.
	if [ "${KIND%%-*}" = research ] && [ -z "$sources" ] && [ -f "$BASE/$1.d/research/budget.txt" ]; then
		echo 'line 0: SOURCES research run without research/sources.tsv' >>"$WORK/found"
	fi
	n=$(awk 'END { print NR }' "$WORK/found")
	cat -- "$WORK/found"
	printf 'problems=%s\n' "$n"
	[ "$n" -eq 0 ]
}

cmd_publish() {
	[ $# -eq 1 ] || bad "publish needs exactly one TOPIC"
	check_topic "$1"
	cmd_lint "$1" >/dev/null || die "lint failed; fix errors before publishing"
	BASE=$(base_of "$1")
	page="$BASE/$1.html"
	[ -f "$page" ] || die "no page $page; run format first"
	out="$BASE/$1.d/publish"
	mkdir -p -- "$out" || die "cannot create $out"
	cp -- "$page" "$out/index.html" || die "cannot write $out/index.html"
	printf '%s\n' "$out"
}

cmd_list() {
	[ $# -eq 0 ] || bad "list takes no arguments"
	[ -d "$ROOT" ] || { printf '(no root yet: %s)\n' "$ROOT"; return 0; }
	for d in "$ROOT"/*.d "$ROOT"/*/[0-9][0-9][0-9][0-9]-*.d; do
		t=${d##*/}
		t=${t%.d}
		[ -f "$d/$t.md" ] || continue
		kind_of "$d/$t.md" || KIND=-
		page=-
		[ ! -f "${d%.d}.html" ] || page="${d%.d}.html"
		printf '%s\t%s\t%s\n' "$t" "$KIND" "$page"
	done
}

main() {
	[ $# -ge 1 ] || { usage >&2; exit 2; }
	c=$1
	shift
	case $c in
		-h | --help | help) usage ;;
		new) cmd_new "$@" ;;
		sources) cmd_sources "$@" ;;
		format) cmd_format "$@" ;;
		publish) cmd_publish "$@" ;;
		lint) cmd_lint "$@" ;;
		list) cmd_list "$@" ;;
		kinds) [ $# -eq 0 ] || bad "kinds takes no arguments"; kinds_list ;;
		*) bad "unknown command $c" ;;
	esac
}

main "$@"
