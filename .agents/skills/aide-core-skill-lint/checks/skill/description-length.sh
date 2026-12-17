#!/bin/sh
# rules: R38
# f, root and rel are set by setup in lib.sh.
# shellcheck disable=SC2154
set -eu
# shellcheck source=/dev/null
. "$(dirname -- "$0")/../lib.sh"
setup "$@"
need_skill
n=$(chars "$(fm_value "$f" description)")
[ "$n" -le 1024 ] || fail "description has $n chars (limit 1024)"
