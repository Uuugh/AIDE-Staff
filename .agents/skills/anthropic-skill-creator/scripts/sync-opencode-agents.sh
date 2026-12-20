#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage: sync-opencode-agents.sh [--check|--write]

Scan .agents/skills for skills marked with:

  metadata:
    opencode-agent: true

--check  Report missing adapters without changing files (default).
--write  Create missing .opencode/agents/<skill>.md adapters.

Existing files are never overwritten.
USAGE
}

mode=check
case "${1:-}" in
  "") ;;
  --check) mode=check ;;
  --write) mode="write" ;;
  -h|--help)
    usage
    exit 0
    ;;
  *)
    echo "Unknown option: $1" >&2
    usage >&2
    exit 2
    ;;
esac

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
root_dir="$(cd "$script_dir/../../../.." && pwd)"
skills_dir="$root_dir/.agents/skills"
agents_dir="$root_dir/.opencode/agents"

if [[ ! -d "$skills_dir" ]]; then
  echo "Skills directory not found: $skills_dir" >&2
  exit 1
fi

if [[ "$mode" == "write" ]]; then
  mkdir -p "$agents_dir"
fi

found=0
created=0
missing=0

while IFS= read -r skill_file; do
  frontmatter="$(awk '
    NR == 1 && $0 == "---" { inside = 1; next }
    inside && $0 == "---" { exit }
    inside { print }
  ' "$skill_file")"

  if ! grep -Eq '^[[:space:]]*opencode-agent:[[:space:]]*true[[:space:]]*$' <<<"$frontmatter"; then
    continue
  fi

  found=$((found + 1))
  skill_dir="$(dirname "$skill_file")"
  skill_name="$(basename "$skill_dir")"
  adapter="$agents_dir/$skill_name.md"
  description="$(printf '%s\n' "$frontmatter" | sed -n 's/^[[:space:]]*description:[[:space:]]*//p' | head -n 1)"
  [[ -n "$description" ]] || description="Use the $skill_name skill."

  if [[ -e "$adapter" ]]; then
    echo "KEEP   $adapter (already exists)"
    continue
  fi

  missing=$((missing + 1))
  if [[ "$mode" == "write" ]]; then
    cat >"$adapter" <<EOF
---
description: $description
mode: subagent
---

Read and follow the \`$skill_name\` skill before working.
    The portable source of truth is:
\`.agents/skills/$skill_name/SKILL.md\`
EOF
    created=$((created + 1))
    echo "CREATE $adapter"
  else
    echo "MISSING $adapter"
  fi
done < <(find "$skills_dir" -mindepth 2 -maxdepth 2 -type f -name SKILL.md -print | sort)

echo "Found $found role-capable skill(s); created $created; missing $missing."

if [[ "$mode" == "check" && "$missing" -gt 0 ]]; then
  exit 1
fi
