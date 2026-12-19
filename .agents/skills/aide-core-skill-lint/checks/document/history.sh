#!/bin/sh
# rules: R242
# f, root and rel are set by setup in lib.sh. History wording is a REVIEW line, not a fail.
# shellcheck disable=SC2154
set -eu
# shellcheck source=/dev/null
. "$(dirname -- "$0")/../lib.sh"
setup "$@"
[ -f "$f" ] || na
awk -v re='(old app|legacy|was changed|used to|previously|no longer|rather than|formerly|was renamed)' '
  tolower($0) ~ re { t = substr($0, 1, 120); printf "line %d: %s\n", NR, t }' "$f"
