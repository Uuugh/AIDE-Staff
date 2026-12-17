#!/bin/sh
# rules: R40
# f, root and rel are set by setup in lib.sh.
# shellcheck disable=SC2154
set -eu
# shellcheck source=/dev/null
. "$(dirname -- "$0")/../lib.sh"
setup "$@"
case $rel in .agents/skills/*/*) na ;; .agents/skills/aide-*) ;; *) na ;; esac
[ -d "$f" ] || na
[ -f "$f/SKILL.md" ] || fail "SKILL.md missing"
