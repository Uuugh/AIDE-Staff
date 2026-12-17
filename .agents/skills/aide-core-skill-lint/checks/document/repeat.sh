#!/bin/sh
# rules: R63
# f, root and rel are set by setup in lib.sh.
# shellcheck disable=SC2154
set -eu
# shellcheck source=/dev/null
. "$(dirname -- "$0")/../lib.sh"
setup "$@"
[ -f "$f" ] || na
out=${AIDE_LINT_CACHE:-}
if [ -z "$out" ]; then out=$(mktemp -d); trap 'rm -rf "$out"' EXIT; fi
if [ ! -f "$out/repeat" ]; then
  list=$({
    [ -f "$root/AGENTS.md" ] && printf '%s\n' "$root/AGENTS.md"
    find "$root/.agents/agents" -maxdepth 1 -type f -name 'aide-*.md' ! -name '*-handoff.md' 2>/dev/null
    find "$root/.agents/skills" -path '*/aide-*/SKILL.md' -type f 2>/dev/null
    find "$root/.agents/skills" -path '*/aide-*/references/*.md' -type f 2>/dev/null
  } | sort -u)
  # shellcheck disable=SC2086
  awk -v root="$root" -v thr=0.8 -v verbose=0 -f "$(dirname -- "$0")/repeat.awk" $list /dev/null > "$out/repeat"
fi
found=$(awk -v p="$rel:" '/^WARN/ { n = split($0, w, " "); for (i = 1; i <= n; i++) if (index(w[i], p) == 1) { sub(/^WARN  /, ""); print; next } }' "$out/repeat")
[ -z "$found" ] || fail "repeated wording: $(printf '%s' "$found" | tr '\n' ';')"
