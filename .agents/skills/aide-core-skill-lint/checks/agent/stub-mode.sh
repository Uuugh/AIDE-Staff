#!/bin/sh
# rules: R102
# f, root and rel are set by setup in lib.sh.
# shellcheck disable=SC2154
set -eu
# shellcheck source=/dev/null
. "$(dirname -- "$0")/../lib.sh"
setup "$@"
case $rel in .opencode/agents/aide-*.md) ;; *) na ;; esac
m=$(fm_value "$f" mode)
case $m in '' | primary | subagent | all) ;; *) fail "mode is '$m' (use primary, subagent or all)" ;; esac
