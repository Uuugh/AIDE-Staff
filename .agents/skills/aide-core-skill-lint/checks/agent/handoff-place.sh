#!/bin/sh
# rules: R115
# f, root and rel are set by setup in lib.sh.
# shellcheck disable=SC2154
set -eu
# shellcheck source=/dev/null
. "$(dirname -- "$0")/../lib.sh"
setup "$@"
[ -f "$f" ] || na
case $(printf '%s' "${rel##*/}" | tr '[:upper:]' '[:lower:]') in *handoff*.md | *aide-*handoff* | handoff-*aide-*) ;; *) na ;; esac
case $rel in .agents/agents/aide-*-handoff.md) ;; *) fail "handoff in the wrong place; use .agents/agents/aide-NAME-handoff.md" ;; esac
