#!/bin/sh
# rules: R19
# f, root and rel are set by setup in lib.sh.
# shellcheck disable=SC2154
set -eu
# shellcheck source=/dev/null
. "$(dirname -- "$0")/../lib.sh"
setup "$@"
need_skill
n=$(wc -l < "$f" | tr -d ' ')
[ "$n" -le 500 ] || fail "SKILL.md has $n lines (limit 500)"
