#!/bin/sh
# rules: R259
# f, root and rel are set by setup in lib.sh.
# shellcheck disable=SC2154
set -eu
# shellcheck source=/dev/null
. "$(dirname -- "$0")/../lib.sh"
setup "$@"
need_agent
[ "$base" = aide-manager ] || na
# The manager file must name each command that only the assistant runs.
for w in 'commit\.sh --approved' 'step_gate' 'judge' 'close'; do
	grep -qi "never.*$w" "$f" || fail "the manager file must say it never runs $w"
done
