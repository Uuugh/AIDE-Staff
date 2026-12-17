#!/bin/sh
# shellcheck disable=SC2154 # the aide_ variables come from paths.sh
# stubs.sh - create the tool stubs for portable agents (AIDE core).
# Shell: POSIX sh. Needs: awk, sed, mkdir, mv, cat, dirname.
set -eu
# shellcheck source=/dev/null
. "$(dirname -- "$0")/../../aide-core/scripts/paths.sh"

DEFAULT_MODE=all
TPL_DIR=$(cd -- "$(dirname -- "$0")" && pwd)/../templates

usage() {
  cat <<'EOF'
Usage:
  stubs.sh [--root DIR] [--mode MODE] [--check] NAME...
  stubs.sh [--root DIR] [--mode MODE] [--check] --all
Reads DIR/.agents/agents/NAME.md (the name and description in its frontmatter) and creates
the missing stubs:
  DIR/.opencode/agents/NAME.md      OpenCode (with the key "mode: MODE")
  DIR/.claude/agents/NAME.md        Claude Code
  DIR/.codex/agents/NAME.toml       Codex
  DIR/.github/agents/NAME.agent.md  GitHub Copilot
--all    uses every DIR/.agents/agents/aide-*.md file.
--mode   sets the OpenCode mode: primary, subagent or all (default: all).
--check  writes nothing. It exits 1 when a stub is missing.
A stub that exists is never changed. It can hold your own model and permission settings.
Default DIR: the office root.
Exit: 0 ok, 1 a stub is missing (--check) or a runtime failure, 2 usage error.
EOF
}

usage_error() { printf 'stubs.sh: %s\n' "$*" >&2; usage >&2; exit 2; }

fm_raw() { # file key: the raw value from the first frontmatter block
  awk -v k="$2" '
    NR == 1 { if ($0 != "---") exit; infm = 1; next }
    infm && $0 == "---" { exit }
    infm {
      i = index($0, ":")
      if (i > 0 && substr($0, 1, i - 1) == k) {
        v = substr($0, i + 1); sub(/^[ \t]+/, "", v); sub(/[ \t]+$/, "", v)
        print v; exit
      }
    }' "$1"
}

esc() { printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g'; }

sedrep() { printf '%s' "$1" | sed 's/[\\&#]/\\&/g'; }

template_for() { # relative path: prints the template file path
  case $1 in
    .opencode/*) printf '%s/stub-opencode.md\n' "$TPL_DIR" ;;
    .codex/*) printf '%s/stub-codex.toml\n' "$TPL_DIR" ;;
    .github/*) printf '%s/stub-copilot.md\n' "$TPL_DIR" ;;
    *) printf '%s/stub-claude.md\n' "$TPL_DIR" ;;
  esac
}

content_for() { # template file; fills {{NAME}} {{DESCRIPTION}} {{MODE}} {{AGENT_FILE}}; uses name, d, root, mode
  sed -e "s#{{NAME}}#$(sedrep "$name")#g" -e "s#{{DESCRIPTION}}#$(sedrep "$d")#g" \
      -e "s#{{MODE}}#$(sedrep "$mode")#g" -e "s#{{AGENT_FILE}}#$(sedrep ".agents/agents/$name.md")#g" "$1"
}

process() { # name
  name=$1
  case $name in ''|*[!A-Za-z0-9_-]*) usage_error "bad agent name: $name" ;; esac
  af="$root/.agents/agents/$name.md"
  if [ ! -f "$af" ]; then
    printf 'stubs.sh: agent file not found: %s\n' "$af" >&2
    rc=1
    return 0
  fi
  fname=$(fm_raw "$af" name)
  if [ "$fname" != "$name" ]; then
    printf 'stubs.sh: frontmatter name is "%s" in %s\n' "$fname" "$af" >&2
    rc=1
    return 0
  fi
  raw=$(fm_raw "$af" description)
  if [ -z "$raw" ]; then
    printf 'stubs.sh: description missing in %s\n' "$af" >&2
    rc=1
    return 0
  fi
  case $raw in
    \"*\") d=${raw#\"}; d=${d%\"} ;;
    *) d=$(esc "$raw") ;;
  esac
  for rel in ".opencode/agents/$name.md" ".claude/agents/$name.md" \
             ".codex/agents/$name.toml" ".github/agents/$name.agent.md"; do
    target="$root/$rel"
    if [ -e "$target" ]; then
      have=$((have + 1))
    elif [ "$check" -eq 1 ]; then
      printf 'missing: %s\n' "$target"
      miss=$((miss + 1))
    else
      tpl=$(template_for "$rel")
      if [ ! -f "$tpl" ]; then
        printf 'stubs.sh: template not found: %s\n' "$tpl" >&2
        rc=1
        continue
      fi
      aide_need_writable "$(dirname -- "$target")"
      mkdir -p -- "$(dirname -- "$target")" || { printf 'stubs.sh: cannot create the folder for %s\n' "$target" >&2; rc=1; continue; }
      if content_for "$tpl" > "$target.new.$$" && mv -- "$target.new.$$" "$target"; then
        printf 'created: %s\n' "$target"
        made=$((made + 1))
      else
        printf 'stubs.sh: cannot write %s\n' "$target" >&2
        rc=1
      fi
    fi
  done
}

main() {
  root=$aide_root
  mode=$DEFAULT_MODE
  check=0
  all=0
  names=''
  rc=0
  have=0
  made=0
  miss=0
  while [ $# -gt 0 ]; do
    case $1 in
      -h|--help) usage; return 0 ;;
      --check) check=1; shift ;;
      --all) all=1; shift ;;
      --root)
        [ $# -ge 2 ] || usage_error "missing value for --root"
        root=$2; shift 2 ;;
      --root=*) root=${1#*=}; shift ;;
      --mode)
        [ $# -ge 2 ] || usage_error "missing value for --mode"
        mode=$2; shift 2 ;;
      --mode=*) mode=${1#*=}; shift ;;
      --) shift; break ;;
      -*) usage_error "unknown option: $1" ;;
      *) names="$names $1"; shift ;;
    esac
  done
  while [ $# -gt 0 ]; do names="$names $1"; shift; done
  case $mode in primary|subagent|all) ;; *) usage_error "--mode must be primary, subagent or all" ;; esac
  if [ "$all" -eq 1 ] && [ -n "$names" ]; then usage_error "use --all or names, not both"; fi
  if [ "$all" -eq 0 ] && [ -z "$names" ]; then usage_error "give an agent NAME or --all"; fi
  [ -d "$root/.agents" ] || usage_error "not found: $root/.agents"

  if [ "$all" -eq 1 ]; then
    for f in "$root"/.agents/agents/aide-*.md; do
      [ -f "$f" ] || continue
      process "$(basename -- "$f" .md)"
    done
  else
    for n in $names; do process "$n"; done
  fi

  printf 'created=%s exists=%s missing=%s\n' "$made" "$have" "$miss"
  [ "$miss" -eq 0 ] && [ "$rc" -eq 0 ]
}

main "$@"
