#!/bin/sh
# rules: R262
# f, root and rel are set by setup in lib.sh.
# shellcheck disable=SC2154
set -eu
# shellcheck source=/dev/null
. "$(dirname -- "$0")/../lib.sh"
setup "$@"
need_skill
n=$(fm_value "$f" name)
grep -qx -- "$n" "$(dirname -- "$0")/name-legacy.txt" && exit 0
w='[A-Za-z0-9]+(_[A-Za-z0-9]+)*'
printf '%s\n' "$n" | grep -Eq "^aide-$w(-skill(-$w(-$w)?)?)?$" ||
  fail "name '$n' is not aide-<word>[-skill[-<word>[-<word>]]]"
