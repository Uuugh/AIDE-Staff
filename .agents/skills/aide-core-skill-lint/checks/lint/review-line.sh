#!/bin/sh
# shellcheck disable=SC2016 # the patterns are literal text of the checked file
# rules: R192
# f, root and rel are set by setup in lib.sh.
# shellcheck disable=SC2154
set -eu
# shellcheck source=/dev/null
. "$(dirname -- "$0")/../lib.sh"
setup "$@"
[ -f "$f" ] || na
grep -q 'REVIEW %s' "$f" || fail "lint.sh does not print the REVIEW line"
grep -q 'printf .\(.\)*. *>> *"\$tmp/review"' "$f" || fail "no-check rules are not collected for review"
