#!/bin/sh
# rules: R42
# f, root and rel are set by setup in lib.sh.
# shellcheck disable=SC2154
set -eu
# shellcheck source=/dev/null
. "$(dirname -- "$0")/../lib.sh"
setup "$@"
case $rel in *.md | *.toml) ;; *) na ;; esac
[ -f "$f" ] || na
# The marker is split so that this script does not match itself.
if grep -q 'TODO''-AIDE:' "$f"; then fail "has a TODO-AIDE marker"; fi
