#!/bin/sh
# rules: R98
# f, root and rel are set by setup in lib.sh.
# shellcheck disable=SC2154
set -eu
# shellcheck source=/dev/null
. "$(dirname -- "$0")/../lib.sh"
setup "$@"
need_agent
case $base in aide-creator-*) ;; *) na ;; esac
grep -q 'aide-manage-common' "$f" || fail "does not name aide-manage-common"
