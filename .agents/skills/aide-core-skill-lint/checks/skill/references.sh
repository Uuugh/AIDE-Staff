#!/bin/sh
# rules: R41
# f, root and rel are set by setup in lib.sh.
# shellcheck disable=SC2154,SC2013
set -eu
# shellcheck source=/dev/null
. "$(dirname -- "$0")/../lib.sh"
setup "$@"
need_skill
missing=''
for r in $(grep -o '[A-Za-z0-9_./-]*references/[A-Za-z0-9_.-][A-Za-z0-9_./-]*' "$f" | sed 's/[.]*$//' | sort -u); do
  case $r in references/*) [ -e "$d/$r" ] || missing="$missing $r" ;; esac
done
[ -z "$missing" ] || fail "names a missing file:$missing"
