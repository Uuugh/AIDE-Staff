#!/bin/sh
# rules: R191
# f, root and rel are set by setup in lib.sh.
# shellcheck disable=SC2154
set -eu
# shellcheck source=/dev/null
. "$(dirname -- "$0")/../lib.sh"
setup "$@"
[ -f "$f" ] || na
grep -q "printf 'FAIL %s %s: %s" "$f" || fail "FAIL lines do not carry the rule id"
