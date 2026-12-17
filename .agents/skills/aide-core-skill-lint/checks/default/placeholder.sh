#!/bin/sh
# rules: R43 R94
# f, root and rel are set by setup in lib.sh.
# shellcheck disable=SC2154
set -eu
# shellcheck source=/dev/null
. "$(dirname -- "$0")/../lib.sh"
setup "$@"
case $rel in *.md | *.toml) ;; *) na ;; esac
[ -f "$f" ] || na
if grep -q '{{[A-Z_]*}}' "$f"; then fail "has a {{PLACEHOLDER}}"; fi
