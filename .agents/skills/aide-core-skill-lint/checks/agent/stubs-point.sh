#!/bin/sh
# rules: R79
# f, root and rel are set by setup in lib.sh.
# shellcheck disable=SC2154
set -eu
# shellcheck source=/dev/null
. "$(dirname -- "$0")/../lib.sh"
setup "$@"
need_agent
bad=''
for s in ".opencode/agents/$base.md" ".claude/agents/$base.md" ".codex/agents/$base.toml" ".github/agents/$base.agent.md"; do
  [ -f "$root/$s" ] || continue
  grep -qF -- "/.agents/agents/$base.md" "$root/$s" || bad="$bad $s"
done
[ -z "$bad" ] || fail "stub does not point to the agent file:$bad"
