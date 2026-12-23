#!/bin/sh
# rules: R247
# f, root and rel are set by setup in lib.sh.
# shellcheck disable=SC2154
set -eu
# shellcheck source=/dev/null
. "$(dirname -- "$0")/../lib.sh"
setup "$@"
need_skill
n=$(fm_value "$f" name)
bad="name '$n' breaks the pattern (1-64 chars, a-z 0-9 and single hyphens)"
[ -n "$n" ] || fail "$bad"
[ "$(chars "$n")" -le 64 ] || fail "$bad"
case $n in -* | *- | *--* | *[!a-z0-9-]*) fail "$bad" ;; esac
