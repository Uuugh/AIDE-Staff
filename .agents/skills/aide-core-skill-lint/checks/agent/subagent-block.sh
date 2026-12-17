#!/bin/sh
# rules: R97
# f, root and rel are set by setup in lib.sh.
# shellcheck disable=SC2154
set -eu
# shellcheck source=/dev/null
. "$(dirname -- "$0")/../lib.sh"
setup "$@"
need_agent
grep -qi 'you are a subagent' "$f" || fail "no main-or-subagent block (phrase: you are a subagent)"
