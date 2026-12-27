#!/bin/sh
# rules: R262
# f, root and rel are set by setup in lib.sh.
# shellcheck disable=SC2154
set -eu
# shellcheck source=/dev/null
. "$(dirname -- "$0")/../lib.sh"
setup "$@"
need_agent
n=$(fm_value "$f" name)
printf '%s\n' "$n" | grep -Eq '^aide-[A-Za-z0-9]+(_[A-Za-z0-9]+)*$' || fail "name '$n' is not aide-<word>"
