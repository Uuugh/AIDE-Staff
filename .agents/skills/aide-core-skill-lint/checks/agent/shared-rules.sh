#!/bin/sh
# rules: R92
# f, root and rel are set by setup in lib.sh.
# shellcheck disable=SC2154
set -eu
# shellcheck source=/dev/null
. "$(dirname -- "$0")/../lib.sh"
setup "$@"
need_agent
grep -q 'AGENTS\.md\|skills/aide-assistant' "$f" || fail "mentions neither AGENTS.md nor the aide-assistant skill"
