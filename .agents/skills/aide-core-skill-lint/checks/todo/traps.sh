#!/bin/sh
# shellcheck disable=SC2016 # the patterns are literal text of the checked file
# rules: R229
# f, root and rel are set by setup in lib.sh.
# shellcheck disable=SC2154
set -eu
# shellcheck source=/dev/null
. "$(dirname -- "$0")/../lib.sh"
setup "$@"
[ -f "$f" ] || na
grep -q "^trap 'exit 130' INT TERM HUP" "$f" || fail "no trap for INT, TERM and HUP"
grep -q "^trap 'exit 141' PIPE" "$f" || fail "no trap for PIPE"
grep -q 'kill -0 "\$p"' "$f" || fail "a lock is not checked for a live owner (kill -0)"
