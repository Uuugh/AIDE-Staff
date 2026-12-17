#!/bin/sh
# rules: R52
# f, root and rel are set by setup in lib.sh.
# shellcheck disable=SC2154
set -eu
# shellcheck source=/dev/null
. "$(dirname -- "$0")/../lib.sh"
setup "$@"
[ -f "$f" ] || na
out=$(awk -v want=sentence -f "$(dirname -- "$0")/prose.awk" "$f")
[ -z "$out" ] || fail "$(printf '%s' "$out" | tr '\n' ';')"
