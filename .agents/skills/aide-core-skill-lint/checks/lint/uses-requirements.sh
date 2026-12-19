#!/bin/sh
# rules: R189
# f, root and rel are set by setup in lib.sh.
# shellcheck disable=SC2154
set -eu
# shellcheck source=/dev/null
. "$(dirname -- "$0")/../lib.sh"
setup "$@"
[ -f "$f" ] || na
grep -q 'checks --for' "$f" || fail "lint.sh does not ask requirements.sh which rules apply"
