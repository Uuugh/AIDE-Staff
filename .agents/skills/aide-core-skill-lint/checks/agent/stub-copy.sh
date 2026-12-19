#!/bin/sh
# rules: R103
# f, root and rel are set by setup in lib.sh.
# shellcheck disable=SC2154
set -eu
# shellcheck source=/dev/null
. "$(dirname -- "$0")/../lib.sh"
setup "$@"
case $rel in .opencode/agents/aide-*.md | .github/agents/aide-*.agent.md | .codex/agents/aide-*.toml) ;; *) na ;; esac
base=${f##*/}
base=${base%.agent.md}; base=${base%.md}; base=${base%.toml}
src=$root/.agents/agents/$base.md
[ -f "$src" ] || na
want_d=$(fm_value "$src" description)
case $rel in
  *.toml) got_d=$(sed -n 's/^description = "\(.*\)"$/\1/p' "$f"); got_n=$(sed -n 's/^name = "\(.*\)"$/\1/p' "$f") ;;
  *) got_d=$(fm_value "$f" description); got_n=$(fm_value "$f" name) ;;
esac
[ "$got_d" = "$want_d" ] || fail "description differs from the agent file"
case $rel in *.toml | *.agent.md) [ "$got_n" = "$base" ] || fail "name is '$got_n', not '$base'" ;; esac
