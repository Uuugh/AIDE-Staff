#!/bin/sh
# rules: R254
# f, root, rel and name are set by setup and need_skill in lib.sh.
# shellcheck disable=SC2154
set -eu
# shellcheck source=/dev/null
. "$(dirname -- "$0")/../lib.sh"
setup "$@"
need_skill
[ "$name" = aide-assistant-skill-conversation ] || na
grep -q 'ASD-STE100' "$f" || fail "conversation skill does not name ASD-STE100 (R254)"
