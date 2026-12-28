#!/bin/sh
# rules: R262
# f, root and rel are set by setup in lib.sh.
# shellcheck disable=SC2154
set -eu
# shellcheck source=/dev/null
. "$(dirname -- "$0")/../lib.sh"
setup "$@"
need_skill
n=$(fm_value "$f" name)
bad="name '$n' breaks the pattern (1-64 chars, a-z A-Z 0-9, single underscores inside a word, hyphens only between levels)"
[ -n "$n" ] || fail "$bad"
[ "$(chars "$n")" -le 64 ] || fail "$bad"
case $n in -* | *- | *--* | *[!a-zA-Z0-9_-]* | _* | *_ | *__* | *-_* | *_-*) fail "$bad" ;; esac
