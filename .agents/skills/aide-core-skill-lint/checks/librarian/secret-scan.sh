#!/bin/sh
# rules: R217
# f, root and rel are set by setup in lib.sh.
# shellcheck disable=SC2154
set -eu
# shellcheck source=/dev/null
. "$(dirname -- "$0")/../lib.sh"
setup "$@"
[ -f "$f" ] || na
grep -q '^has_secret()' "$f" || fail "no has_secret check"
n=$(grep -c 'refuse_secret ' "$f" || :)
[ "$n" -ge 3 ] || fail "refuse_secret is called $n times; each text input needs it"
