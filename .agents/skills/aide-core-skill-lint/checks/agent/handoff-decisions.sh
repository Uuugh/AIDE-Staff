#!/bin/sh
# rules: R119
# f, root and rel are set by setup in lib.sh.
# shellcheck disable=SC2154
set -eu
# shellcheck source=/dev/null
. "$(dirname -- "$0")/../lib.sh"
setup "$@"
need_handoff
n=$(awk '$0 == "## Decisions" { s = 1; next } s && /^## / { exit } s && $0 !~ /^[ \t]*$/ && $0 != "(none)" { c++ } END { print c + 0 }' "$f")
[ "$n" -le 1 ] || fail "Decisions section has $n lines (limit 1)"
