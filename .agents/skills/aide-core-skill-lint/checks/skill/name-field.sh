#!/bin/sh
# rules: R247
# f, root and rel are set by setup in lib.sh.
# shellcheck disable=SC2154
set -eu
# shellcheck source=/dev/null
. "$(dirname -- "$0")/../lib.sh"
setup "$@"
need_skill
n=$(fm_value "$f" name)
[ "$n" = "$name" ] || fail "frontmatter name is '$n'"
