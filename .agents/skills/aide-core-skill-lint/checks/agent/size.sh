#!/bin/sh
# rules: R240
# f, root and rel are set by setup in lib.sh.
# shellcheck disable=SC2154
set -eu
# shellcheck source=/dev/null
. "$(dirname -- "$0")/../lib.sh"
setup "$@"
need_agent
n=$(wc -l < "$f" | tr -d ' ')
[ "$n" -le 40 ] || fail "agent file has $n lines (limit 40, R240)"
