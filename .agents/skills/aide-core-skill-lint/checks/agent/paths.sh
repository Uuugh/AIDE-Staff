#!/bin/sh
# rules: R93
# f, root and rel are set by setup in lib.sh.
# shellcheck disable=SC2154,SC2013
set -eu
# shellcheck source=/dev/null
. "$(dirname -- "$0")/../lib.sh"
setup "$@"
need_agent
missing=''
for p in $(grep -o '\.agents/[A-Za-z0-9_./-]*' "$f" | sed 's/[.]*$//' | sort -u); do
  case $p in *-handoff.md | .agents/ | *NAME*) continue ;; esac
  [ -e "$root/$p" ] || missing="$missing $p"
done
[ -z "$missing" ] || fail "refers to a missing path:$missing"
