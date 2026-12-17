#!/bin/sh
# rules: R35 R90
# f, root and rel are set by setup in lib.sh.
# shellcheck disable=SC2154
set -eu
# shellcheck source=/dev/null
. "$(dirname -- "$0")/../lib.sh"
setup "$@"
need_agent
n=$(fm_value "$f" name)
[ "$n" = "$base" ] || fail "frontmatter name is '$n'"
