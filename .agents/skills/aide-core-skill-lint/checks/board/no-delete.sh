#!/bin/sh
# shellcheck disable=SC2016 # the patterns are literal text of the checked file
# rules: R163
# f, root and rel are set by setup in lib.sh.
# shellcheck disable=SC2154
set -eu
# shellcheck source=/dev/null
. "$(dirname -- "$0")/../lib.sh"
setup "$@"
[ -f "$f" ] || na
# A read message is moved to read/, never removed. Only temporary files may be removed.
if grep -n 'rm .*\$BOARD\|rm .*/read/' "$f" >/dev/null; then fail "board.sh removes a board message"; fi
