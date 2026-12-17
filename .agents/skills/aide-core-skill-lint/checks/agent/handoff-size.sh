#!/bin/sh
# rules: R118
# f, root and rel are set by setup in lib.sh.
# shellcheck disable=SC2154
set -eu
# shellcheck source=/dev/null
. "$(dirname -- "$0")/../lib.sh"
setup "$@"
need_handoff
n=$(wc -c < "$f" | tr -d ' ')
[ "$n" -le 8192 ] || fail "handoff is $n bytes (limit 8192)"
