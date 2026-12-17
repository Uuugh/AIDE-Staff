#!/bin/sh
# rules: R39
# f, root and rel are set by setup in lib.sh.
# shellcheck disable=SC2154
set -eu
# shellcheck source=/dev/null
. "$(dirname -- "$0")/../lib.sh"
setup "$@"
need_skill
n=$(chars "$(fm_value "$f" compatibility)")
[ "$n" -le 500 ] || fail "compatibility has $n chars (limit 500)"
