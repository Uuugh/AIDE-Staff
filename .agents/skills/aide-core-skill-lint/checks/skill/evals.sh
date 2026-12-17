#!/bin/sh
# rules: R16
# f, root and rel are set by setup in lib.sh.
# shellcheck disable=SC2154
set -eu
# shellcheck source=/dev/null
. "$(dirname -- "$0")/../lib.sh"
setup "$@"
need_skill
ev=$d/evals/evals.json
[ -f "$ev" ] || fail "evals/evals.json missing (2 or 3 test prompts expected)"
# Text count of the "prompt" keys; no JSON parser is used.
n=$(grep -o '"prompt"[[:space:]]*:' "$ev" | wc -l | tr -d ' ')
[ "$n" -ge 2 ] && [ "$n" -le 3 ] || fail "evals.json has $n prompts (expected 2 or 3)"
