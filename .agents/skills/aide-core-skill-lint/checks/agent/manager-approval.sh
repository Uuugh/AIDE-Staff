#!/bin/sh
# rules: R236
# f, root and rel are set by setup in lib.sh.
# shellcheck disable=SC2154
set -eu
# shellcheck source=/dev/null
. "$(dirname -- "$0")/../lib.sh"
setup "$@"
need_agent
[ "$base" = aide-manager ] || na
grep -qi 'never.*todo\.sh ok' "$f" || fail "the manager file must say it never runs todo.sh ok"
grep -qi 'never.*commit\.sh --approved' "$f" || fail "the manager file must say it never runs commit.sh --approved"
