#!/bin/sh
# shellcheck disable=SC2016 # the patterns are literal text of the checked file
# rules: R146 R147 R148 R149 R150 R151 R152 R153 R155 R253
# f, root and rel are set by setup in lib.sh.
# shellcheck disable=SC2154
set -eu
# shellcheck source=/dev/null
. "$(dirname -- "$0")/../lib.sh"
setup "$@"
[ -f "$f" ] || na
case $rel in *aide-core-skill-scribe/scripts/scribe.sh) ;; *) na ;; esac
command -v pandoc >/dev/null 2>&1 || fail "pandoc is missing; scribe cannot be tested"
# Bad input: each fixture must make scribe.sh report its code (lint) or drop its text (format).
# Runs scribe.sh from this copy, with a scratch deliverables folder.
S=$f
t=$(mktemp -d) || fail "mktemp failed"
trap 'rm -rf "$t"' EXIT
export AIDE_DELIVERABLES_DIR="$t"
bad=''
mk() { mkdir -p "$t/$1.d"; printf '%s\n' "$2" > "$t/$1.d/$1.md"; }
lint_has() { out=$(sh "$S" lint "$1" 2>&1 || :); printf '%s\n' "$out" | grep -qw "$2" || bad="$bad $3:$2"; }
html_lacks() { sh "$S" format "$1" >/dev/null 2>&1 || bad="$bad $2:format"; ! grep -q -- "$3" "$t/$1.html" || bad="$bad $2:$3"; }
lint_lacks() { out=$(sh "$S" lint "$1" 2>&1 || :); ! printf '%s\n' "$out" | grep -qw "$2" || bad="$bad $3:good-$2"; }
mk fx-kind 'no kind line'
lint_has fx-kind KIND R149
mk fx-todo "$(printf '<!-- kind: default -->\n# T\n\nTODO: write it\n')"
lint_has fx-todo TODO R150
mk fx-fence "$(printf '<!-- kind: default -->\n# T\n\n```sh\necho open\n')"
lint_has fx-fence FENCE R150
mk fx-table "$(printf '<!-- kind: default -->\n# T\n\n| a | b |\n|---|---|\n| 1 |\n')"
lint_has fx-table TABLE R150
mk fx-raw "$(printf '<!-- kind: default -->\n# T\n\n<div>zqxraw</div>\n')"
lint_has fx-raw RAW_HTML R151
mk fx-link "$(printf '<!-- kind: default -->\n# T\n\n[x](javascript:zqxjs)\n')"
lint_has fx-link UNSAFE_LINK R151
mk fx-step "$(printf '<!-- kind: default -->\n# T\n\n- [ ] 1 one\n- [ ] 1 two\n')"
lint_has fx-step DUPLICATE_STEP R152
mk fx-help "$(printf '<!-- kind: help -->\n# T\n\n```sh\nset -e\n```\n')"
lint_has fx-help SET_E R153
mk fx-exit "$(printf '<!-- kind: help -->\n# T\n\n```sh\nexit\n```\n')"
lint_has fx-exit BARE_EXIT R153
mk fx-ph "$(printf '<!-- kind: help -->\n# T\n\n```sh\nrun <NAME>\n```\n')"
lint_has fx-ph SHELL_PLACEHOLDER R153
# R253: a job needs a title of 3 or more words; code is ignored.
for n in 1 2 3 4; do
	case $n in
	1) txt='Job 61' ;;
	2) txt='jobs 61 and 63' ;;
	3) txt='Job 61: Title' ;;
	4) txt='Job 61, Title' ;;
	esac
	mk "fx-jb$n" "$(printf '<!-- kind: default -->\n# T\n\n%s\n' "$txt")"
	lint_has "fx-jb$n" JOB_TITLE R253
done
mk fx-jgood "$(printf '<!-- kind: default -->\n# T\n\nJob 61, Scribe lint job mentions need titles.\n\nJob 61: Scribe lint job mentions need titles\n\n`job.py step_begin 71`\n\n```sh\necho Job 61\n```\n')"
lint_lacks fx-jgood JOB_TITLE R253
mk fx-html "$(printf '<!-- kind: default -->\n# T\n\nzqxcom\n<!-- zqxcomment -->\n[a](https://example.com/zqxok)\n\n## Head {zqxattr=1}\n')"
html_lacks fx-html R146 zqxcomment
html_lacks fx-html R148 zqxattr
rc=0
msg=$(PANDOC=/nonexistent/pandoc sh "$S" format fx-html 2>&1) || rc=$?
{ [ "$rc" = 1 ] && printf '%s\n' "$msg" | grep -q 'pandoc not found'; } || bad="$bad R155:no-pandoc-message"
[ -n "$bad" ] || exit 0
printf 'scribe selftest failed:%s\n' "$bad"
exit 1
