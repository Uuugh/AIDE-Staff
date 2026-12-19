#!/bin/sh
# rules: R234
# f, root and rel are set by setup in lib.sh.
# shellcheck disable=SC2154
set -eu
# shellcheck source=/dev/null
. "$(dirname -- "$0")/../lib.sh"
setup "$@"
need_skill
[ "$name" = aide-assistant ] || na
n=$(wc -l < "$f" | tr -d ' ')
[ "$n" -le 40 ] || fail "SKILL.md of aide-assistant has $n lines (limit 40)"
