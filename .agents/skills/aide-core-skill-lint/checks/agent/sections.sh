#!/bin/sh
# rules: R100
# f, root and rel are set by setup in lib.sh.
# shellcheck disable=SC2154
set -eu
# shellcheck source=/dev/null
. "$(dirname -- "$0")/../lib.sh"
setup "$@"
need_agent
# Each section must be present, in this order.
line=0
for h in 'Before you start' 'Rules' 'Return'; do
  n=$(grep -n "^## $h\$" "$f" | head -n 1 | cut -d: -f1)
  [ -n "$n" ] || fail "no section '## $h'"
  [ "$n" -gt "$line" ] || fail "section '## $h' is out of order"
  line=$n
done
