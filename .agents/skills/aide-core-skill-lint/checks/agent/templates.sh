#!/bin/sh
# rules: R200
# f, root and rel are set by setup in lib.sh.
# shellcheck disable=SC2154
set -eu
# shellcheck source=/dev/null
. "$(dirname -- "$0")/../lib.sh"
setup "$@"
need_agent
missing=''
for t in agent.md stub-opencode.md stub-claude.md stub-codex.toml stub-copilot.md; do
  [ -f "$root/.agents/skills/aide-manager-skill-build-agent/templates/$t" ] || missing="$missing $t"
done
[ -z "$missing" ] || fail "template missing:$missing"
