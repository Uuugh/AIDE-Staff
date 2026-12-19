#!/bin/sh
# rules: R104
# f, root and rel are set by setup in lib.sh.
# shellcheck disable=SC2154
set -eu
# shellcheck source=/dev/null
. "$(dirname -- "$0")/../lib.sh"
setup "$@"
case $rel in .opencode/agents/aide-*.md | .github/agents/aide-*.agent.md | .codex/agents/aide-*.toml) ;; *) na ;; esac
grep -q 'Read and follow `\?\.agents/agents/' "$f" || fail "stub does not say to read and follow the agent file"
n=$(wc -l < "$f" | tr -d ' ')
[ "$n" -le 14 ] || fail "stub has $n lines (a stub only points)"
