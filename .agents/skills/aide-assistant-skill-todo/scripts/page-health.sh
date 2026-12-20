#!/bin/sh
# page-health.sh - check that the staff to-do page exists and is not older than its list.
# Prints one line: OK, STALE or MISSING. Exit: 0 OK, 1 STALE or MISSING, 2 usage error.
# Shell: POSIX sh. Needs: opencode (GET of the artifact), stat (GNU -c or BSD -f), cat.
# Reads the artifact id from the list folder (staff-todo.d/artifact-id); the page is
# publish/index.html and the list is staff-todo.md in the same folder.
set -eu
# shellcheck source=/dev/null
. "$(dirname -- "$0")/../../aide-core/scripts/paths.sh"

OPENCODE=${AIDE_OPENCODE_CMD:-opencode}
ARTIFACT_DIR=${AIDE_ARTIFACT_DIRECTORY:-/home/aide/staff}
LIST=staff-todo
MAX_LAG=600
# shellcheck disable=SC2154 # aide_deliverables comes from paths.sh
ID_FILE=$aide_deliverables/$LIST.d/artifact-id

usage() {
	cat <<USAGE
Usage: page-health.sh [--id-file FILE]
  Print one line for the staff to-do page:
  OK       the artifact exists and the page is at most 10 minutes older than the list
  STALE    the page is more than 10 minutes older than the list
  MISSING  the artifact does not exist, or its id file is missing or empty
  --id-file FILE  the artifact-id file (default: the staff-todo list folder). The page
                  and the list are read from the same folder.
Exit: 0 OK, 1 STALE or MISSING, 2 usage error.
USAGE
}

bad() { printf 'page-health: %s\nTry: page-health.sh --help\n' "$*" >&2; exit 2; }
die() { printf 'page-health: %s\n' "$*" >&2; exit 1; }

# Modification time in seconds: GNU stat first, then BSD stat.
mtime() {
	stat -c %Y -- "$1" 2>/dev/null || stat -f %m -- "$1" 2>/dev/null
}

# True when the artifact GET succeeds and its body names the id. A 404 fails the GET.
artifact_exists() {
	out=$("$OPENCODE" api get "/api/experimental/artifacts/$1" \
		-H "x-opencode-directory:$ARTIFACT_DIR" 2>/dev/null) || return 1
	case $out in *"\"id\":\"$1\""*) return 0 ;; esac
	return 1
}

main() {
	while [ $# -gt 0 ]; do
		case $1 in
		-h | --help) usage; exit 0 ;;
		--id-file=*) ID_FILE=${1#--id-file=}; shift ;;
		--id-file)
			[ $# -ge 2 ] || bad "--id-file needs a value"
			ID_FILE=$2; shift 2 ;;
		--) shift; break ;;
		-*) bad "unknown option: $1" ;;
		*) break ;;
		esac
	done
	[ $# -eq 0 ] || bad "unexpected argument: $1"
	[ -n "$ID_FILE" ] || bad "--id-file is empty"
	command -v "$OPENCODE" >/dev/null 2>&1 || die "opencode is required"

	DIR=$(dirname -- "$ID_FILE")
	id=''
	if [ -f "$ID_FILE" ]; then
		id=$(cat -- "$ID_FILE") || id=''
	fi
	case $id in
	art_[A-Za-z0-9]*) ;;
	*)
		printf 'MISSING\n'
		die "no artifact id in $ID_FILE"
		;;
	esac

	if ! artifact_exists "$id"; then
		printf 'MISSING\n'
		die "artifact not found or not readable: $id"
	fi

	page=$DIR/publish/index.html
	list=$DIR/$LIST.md
	[ -f "$page" ] || die "missing page: $page"
	[ -f "$list" ] || die "missing list: $list"
	page_t=$(mtime "$page") || die "cannot read the time of $page"
	list_t=$(mtime "$list") || die "cannot read the time of $list"
	case $page_t$list_t in *[!0-9]*) die "bad modification time" ;; esac

	if [ $((page_t + MAX_LAG)) -lt "$list_t" ]; then
		printf 'STALE\n'
		exit 1
	fi
	printf 'OK\n'
	exit 0
}

main "$@"
