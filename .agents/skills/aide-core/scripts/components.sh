#!/bin/sh
# shellcheck disable=SC2154 # the aide_ variables come from paths.sh
# components.sh - print a Markdown table of all AIDE agents, skills and scripts (AIDE core).
# Shell: POSIX sh. Needs: awk, basename, grep, sed.
set -eu
# shellcheck source=/dev/null
. "$(dirname -- "$0")/../../aide-core/scripts/paths.sh"

usage() {
  cat <<'EOF'
Usage: components.sh [--root DIR] [--type agent|skill|script]
Prints a Markdown table: Type | Name | Purpose | Stubs.
  agent:  DIR/.agents/agents/aide-*.md (not *-handoff.md). Stubs = how many of the
          4 tool stubs exist (OpenCode, Claude Code, Codex, Copilot), like 4/4.
  skill:  DIR/.agents/skills/aide-*/ that contain a SKILL.md.
  script: DIR/.agents/skills/aide-*/scripts/*.sh, named folder/script.
Purpose is the first sentence of the description (script: the header comment on
line 2), at most 89 characters. Stubs is - for skills and scripts.
Options: --root DIR (default: the office root), --type TYPE (one type only), -h, --help.
Exit: 0 ok, 2 usage error.
EOF
}

usage_error() { printf 'components.sh: %s\n' "$*" >&2; usage >&2; exit 2; }

root=$aide_root
only=''

while [ $# -gt 0 ]; do
  case $1 in
    -h|--help) usage; exit 0 ;;
    --root)
      [ $# -ge 2 ] || usage_error "--root needs a value"
      root=$2; shift 2 ;;
    --root=*) root=${1#--root=}; shift ;;
    --type)
      [ $# -ge 2 ] || usage_error "--type needs a value"
      only=$2; shift 2 ;;
    --type=*) only=${1#--type=}; shift ;;
    *) usage_error "unknown option: $1" ;;
  esac
done

case $only in
  ''|agent|skill|script) ;;
  *) usage_error "bad --type: $only (use agent, skill or script)" ;;
esac
[ -d "$root" ] || usage_error "not a directory: $root"

fm_value() { # file key: value from the first frontmatter block
  awk -v k="$2" '
    NR == 1 { if ($0 != "---") exit; infm = 1; next }
    infm && $0 == "---" { exit }
    infm {
      i = index($0, ":")
      if (i > 0 && substr($0, 1, i - 1) == k) {
        v = substr($0, i + 1); sub(/^[ \t]+/, "", v); gsub(/^"|"$/, "", v)
        print v; exit
      }
    }' "$1"
}

# stdin: one text line. Output: first sentence, cut under 90 chars, | escaped.
tidy() {
  awk '
    {
      s = $0
      i = index(s, ". ")
      if (i > 0) s = substr(s, 1, i)
      sub(/[ \t]+$/, "", s)
      if (length(s) >= 90) {
        s = substr(s, 1, 86)
        if (substr($0, 87, 1) != " ") sub(/[ \t]+[^ \t]*$/, "", s)
        sub(/[ \t]+$/, "", s)
        s = s "..."
      }
      gsub(/\|/, "\\|", s)
      print s
    }'
}

row() { printf '| %s | %s | %s | %s |\n' "$1" "$2" "$3" "$4"; }

want() { [ -z "$only" ] || [ "$only" = "$1" ]; }

printf '| Type | Name | Purpose | Stubs |\n|---|---|---|---|\n'

if want agent; then
  for f in "$root"/.agents/agents/aide-*.md; do
    [ -f "$f" ] || continue
    case $f in *-handoff.md) continue ;; esac
    n=$(basename "$f" .md)
    p=$(fm_value "$f" description | tidy)
    c=0
    for s in ".opencode/agents/$n.md" ".claude/agents/$n.md" \
      ".codex/agents/$n.toml" ".github/agents/$n.agent.md"; do
      if [ -f "$root/$s" ]; then c=$((c + 1)); fi
    done
    row Agent "$n" "$p" "$c/4"
  done
fi

if want skill; then
  for d in "$root"/.agents/skills/aide-*/; do
    [ -f "${d}SKILL.md" ] || continue
    n=$(basename "$d")
    p=$(fm_value "${d}SKILL.md" description | tidy)
    row Skill "$n" "$p" -
  done
fi

if want script; then
  for f in "$root"/.agents/skills/aide-*/scripts/*.sh; do
    [ -f "$f" ] || continue
    d=${f%/scripts/*}
    n=$(basename "$d")/$(basename "$f")
    p=$(sed -n '2p' "$f" | awk '{ i = index($0, " - "); if (i > 0) print substr($0, i + 3) }' |
      sed -e 's/[ 	]*(AIDE core)[ 	.]*$//' | tidy)
    [ -n "$p" ] || p='(no header)'
    row Script "$n" "$p" -
  done
fi
