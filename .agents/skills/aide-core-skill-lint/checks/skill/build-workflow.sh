#!/bin/sh
# rules: R218
# f, root and rel are set by setup in lib.sh.
# shellcheck disable=SC2154
set -eu
# shellcheck source=/dev/null
. "$(dirname -- "$0")/../lib.sh"
setup "$@"
need_skill
case $name in aide-manager-skill-build | aide-manager-skill-build-*) ;; *) na ;; esac
[ -f "$d/workflow.txt" ] || fail "no workflow.txt for todo.sh load"
