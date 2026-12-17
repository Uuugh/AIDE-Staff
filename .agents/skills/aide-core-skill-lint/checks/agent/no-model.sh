#!/bin/sh
# rules: R81
# f, root and rel are set by setup in lib.sh.
# shellcheck disable=SC2154
set -eu
# shellcheck source=/dev/null
. "$(dirname -- "$0")/../lib.sh"
setup "$@"
need_agent
if awk 'NR == 1 { if ($0 != "---") exit 1; next } $0 == "---" { exit } /^(model|permission[a-z_]*)[ \t]*:/ { x = 1 } END { exit !x }' "$f"; then
  fail "frontmatter has a model or permission key; put it in the stub"
fi
