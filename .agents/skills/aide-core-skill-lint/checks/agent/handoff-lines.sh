#!/bin/sh
# rules: R117
# f, root and rel are set by setup in lib.sh.
# shellcheck disable=SC2154
set -eu
# shellcheck source=/dev/null
. "$(dirname -- "$0")/../lib.sh"
setup "$@"
need_handoff
n=$(wc -l < "$f" | tr -d ' ')
[ "$n" -lt 120 ] || fail "handoff has $n lines (limit 119)"
