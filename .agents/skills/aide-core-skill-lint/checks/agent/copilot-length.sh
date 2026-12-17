#!/bin/sh
# rules: R95
# f, root and rel are set by setup in lib.sh.
# shellcheck disable=SC2154
set -eu
# shellcheck source=/dev/null
. "$(dirname -- "$0")/../lib.sh"
setup "$@"
need_agent
s=$root/.github/agents/$base.agent.md
[ -f "$s" ] || na
n=$(wc -m < "$s" | tr -d ' ')
[ "$n" -le 30000 ] || fail "Copilot stub has $n characters (limit 30000)"
