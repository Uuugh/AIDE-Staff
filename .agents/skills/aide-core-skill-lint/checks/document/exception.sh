#!/bin/sh
# rules: R237
# f, root and rel are set by setup in lib.sh. Wording with an exception is a REVIEW line, not a fail.
# shellcheck disable=SC2154
set -eu
# shellcheck source=/dev/null
. "$(dirname -- "$0")/../lib.sh"
setup "$@"
[ -f "$f" ] || na
awk -v re='(^|[^a-z])(except|unless|exception|special case|only when)([^a-z]|$)' '
  tolower($0) ~ re { t = substr($0, 1, 120); printf "line %d: %s\n", NR, t }' "$f"
