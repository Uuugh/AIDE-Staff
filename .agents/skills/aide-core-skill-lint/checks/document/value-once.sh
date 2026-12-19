#!/bin/sh
# rules: R241
# f, root and rel are set by setup in lib.sh. A value with a unit in two files is a REVIEW line.
# shellcheck disable=SC2154
set -eu
# shellcheck source=/dev/null
. "$(dirname -- "$0")/../lib.sh"
setup "$@"
[ -f "$f" ] || na
U='(lines?|words?|bytes|minutes?|seconds?|hours?|days?|items?|characters|sentences|bullets|KB|MB)'
vals=$(grep -oE "[0-9]+ $U" "$f" | sort -u || true)
[ -n "$vals" ] || exit 0
others=$({
  [ -f "$root/AGENTS.md" ] && printf '%s\n' "$root/AGENTS.md"
  find "$root/.agents/agents" -maxdepth 1 -type f -name 'aide-*.md' ! -name '*-handoff.md' 2>/dev/null
  find "$root/.agents/skills" \( -path '*/aide-*/SKILL.md' -o -path '*/aide-*/references/*.md' \) -type f 2>/dev/null
  printf '%s\n' "$root/.agents/skills/aide-requirements/requirements.tsv"
} | sort -u | grep -v -x -F "$f" || true)
printf '%s\n' "$vals" | while IFS= read -r v; do
  [ -n "$v" ] || continue
  where=''
  for g in $others; do
    [ -f "$g" ] || continue
    grep -qE "(^|[^0-9])$v([^0-9a-zA-Z]|\$)" "$g" 2>/dev/null && where="$where ${g#"$root"/}"
  done
  [ -z "$where" ] || { ln=$(grep -nE "(^|[^0-9])$v([^0-9a-zA-Z]|\$)" "$f" | head -1 | cut -d: -f1); printf 'line %s: %s also in%s\n' "$ln" "$v" "$where"; }
done
