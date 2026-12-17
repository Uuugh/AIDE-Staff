#!/bin/sh
# rules: R96
# f, root and rel are set by setup in lib.sh.
# shellcheck disable=SC2154
set -eu
# shellcheck source=/dev/null
. "$(dirname -- "$0")/../lib.sh"
setup "$@"
need_agent
s=$root/.codex/agents/$base.toml
[ -f "$s" ] || na
missing=''
for key in name description developer_instructions; do
  grep -q "^[[:space:]]*${key}[[:space:]]*=" "$s" || missing="$missing $key"
done
[ -z "$missing" ] || fail "Codex stub lacks:$missing"
