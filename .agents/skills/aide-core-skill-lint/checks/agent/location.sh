#!/bin/sh
# rules: R77
# f, root and rel are set by setup in lib.sh.
# shellcheck disable=SC2154
set -eu
# shellcheck source=/dev/null
. "$(dirname -- "$0")/../lib.sh"
setup "$@"
case $rel in *-handoff.md) na ;; .agents/aide-*.md) fail "agent file is in the wrong place; move it to .agents/agents/" ;; esac
need_agent
