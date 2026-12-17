#!/bin/sh
# rules: R44
# f, root and rel are set by setup in lib.sh.
# shellcheck disable=SC2154
set -eu
# shellcheck source=/dev/null
. "$(dirname -- "$0")/../lib.sh"
setup "$@"
[ -f "$f" ] || na
syn='sh'
case $(head -n 1 "$f") in *bash*) syn=bash ;; esac
"$syn" -n "$f" 2>/dev/null || fail "syntax error ($syn -n)"
