#!/bin/sh
# rules: R78
# f, root and rel are set by setup in lib.sh.
# shellcheck disable=SC2154
set -eu
# shellcheck source=/dev/null
. "$(dirname -- "$0")/../lib.sh"
setup "$@"
need_agent
missing=''
for s in ".opencode/agents/$base.md" ".claude/agents/$base.md" ".codex/agents/$base.toml" ".github/agents/$base.agent.md"; do
  [ -f "$root/$s" ] || missing="$missing $s"
done
[ -z "$missing" ] || fail "stub missing:$missing"
