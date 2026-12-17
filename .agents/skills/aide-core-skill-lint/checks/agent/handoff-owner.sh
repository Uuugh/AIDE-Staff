#!/bin/sh
# rules: R116
# f, root and rel are set by setup in lib.sh.
# shellcheck disable=SC2154
set -eu
# shellcheck source=/dev/null
. "$(dirname -- "$0")/../lib.sh"
setup "$@"
need_handoff
[ -f "$root/.agents/agents/$base.md" ] || [ -d "$root/.agents/skills/$base" ] || fail "handoff has no matching agent or skill"
