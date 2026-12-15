#!/bin/sh
# lint-agents.sh - lint aide-* agents, their tool stubs and their handoffs.
# Shell: POSIX sh. Needs: awk, basename, grep, sed, sort, wc, tr.
set -eu

usage() {
  cat <<'EOF'
Usage: lint-agents.sh [--root DIR] [--strict] [--verbose] [NAME ...]
Lints the aide-* agents under DIR/.agents/agents. Default: all of them.
NAME is an agent name (aide-foo) or the short form (foo).
  FAIL: agent file missing; frontmatter name differs from the file name;
        description missing; the file does not mention AGENTS.md or the
        aide-assistant skill; a .agents/ path in the file does not exist (a
        handoff path may be missing); a stub exists but does not point to the
        agent file; the Copilot stub (.github/agents/NAME.agent.md) is over
        30000 characters (official prompt limit, counted with wc -m); the Codex
        stub (.codex/agents/NAME.toml) lacks a line starting with name,
        description or developer_instructions and an equals sign (a text check
        only: no TOML parser is available, so syntax is not validated); the handoff has more than one non-blank line in Decisions
        (the pointer) or is over 8192 bytes.
  Repo-wide checks (run only when no NAME is given):
  FAIL: an aide-*.md agent file directly in DIR/.agents (move it to
        .agents/agents/); a handoff for an AIDE agent outside
        .agents/agents/aide-NAME-handoff.md; the section named in
        .github/copilot-instructions.md is missing from AGENTS.md.
  WARN: a handoff with no matching agent or skill; CLAUDE.md is missing or lacks
        the line @AGENTS.md.
  WARN: TODO-AIDE: markers; a stub for OpenCode, Claude Code, Codex or Copilot
        is missing (--strict makes that a FAIL); the frontmatter has a model or
        permission key (settings belong in the stub); the agent file is over 60
        lines (keep it thin); the file lacks the phrase "you are a subagent"
        (the main-or-subagent block); an aide-creator-* agent does not name
        aide-manage-common.
Prints only WARN and FAIL lines plus a summary line, unless --verbose is set.
Default DIR: /workspace.
Exit: 0 no failures, 1 failures, 2 usage error.
EOF
}

usage_error() { printf 'lint-agents.sh: %s\n' "$*" >&2; usage >&2; exit 2; }

TPL_DIR=$(cd -- "$(dirname -- "$0")" && pwd)/../templates
fail=0
warn=0
verbose=0
strict=0

ok() { if [ "$verbose" -eq 1 ]; then printf 'ok    %s\n' "$*"; fi; }
bad() { printf 'FAIL  %s\n' "$*"; fail=$((fail + 1)); }
note() { printf 'WARN  %s\n' "$*"; warn=$((warn + 1)); }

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

check_handoff() { # base
  h="$root/.agents/agents/$1-handoff.md"
  [ -f "$h" ] || return 0
  extra=$(awk '
    $0 == "## Decisions" { insec = 1; next }
    insec && /^## / { exit }
    insec && $0 !~ /^[ \t]*$/ && $0 != "(none)" { c++ }
    END { print c + 0 }' "$h")
  if [ "$extra" -le 1 ]; then
    ok "$1: handoff Decisions section is short"
  else
    bad "$1: handoff Decisions has $extra lines (limit 1, the pointer). Move decisions to decisions.sh add"
  fi
  size=$(wc -c < "$h" | tr -d ' ')
  if [ "$size" -le 8192 ]; then
    ok "$1: handoff is $size bytes"
  else
    bad "$1: handoff is $size bytes (limit 8192). Trim Done and Verified facts"
  fi
}

check_entry_points() {
  f="$root/AGENTS.md"
  [ -f "$f" ] || return 0
  if [ -f "$root/CLAUDE.md" ] && grep -qxF '@AGENTS.md' "$root/CLAUDE.md"; then
    ok "CLAUDE.md imports AGENTS.md"
  else
    note "CLAUDE.md is missing, or it does not contain the line @AGENTS.md"
  fi
  c="$root/.github/copilot-instructions.md"
  if [ -f "$c" ]; then
    sec=$(sed -n 's/.*its section "\([^"]*\)".*/\1/p' "$c" | head -n 1)
    if [ -z "$sec" ] || grep -qF -- "$sec" "$f"; then ok "copilot-instructions.md section name exists in AGENTS.md"; else bad "copilot-instructions.md names a section missing from AGENTS.md: $sec"; fi
  fi
}

check_handoffs() {
  # Rule: the handoff of agent aide-X is .agents/agents/aide-X-handoff.md, beside aide-X.md.
  find "$root" -path "$root/repo" -prune -o -path '*/node_modules' -prune -o -type f \
    \( -iname '*aide-*handoff*' -o -iname 'handoff-*aide-*' \) -print 2>/dev/null |
  while IFS= read -r h; do
    case $h in "$root"/.agents/agents/aide-*-handoff.md) continue ;; esac
    printf 'misplaced %s\n' "$h"
  done > "$tmp"
  while IFS= read -r line; do
    bad "handoff in the wrong place: ${line#misplaced }. Use .agents/agents/aide-NAME-handoff.md"
  done < "$tmp"
  for h in "$root"/.agents/agents/aide-*-handoff.md; do
    [ -f "$h" ] || continue
    n=$(basename -- "$h" -handoff.md)
    if [ -f "$root/.agents/agents/$n.md" ] || [ -d "$root/.agents/skills/$n" ]; then
      ok "$n: handoff has a matching agent or skill"
    else
      note "$n: handoff has no matching agent file or skill"
    fi
  done
}

check_stub_format() { # base stub
  case $2 in
    *.agent.md)
      chars=$(wc -m < "$root/$2" | tr -d ' ')
      if [ "$chars" -le 30000 ]; then
        ok "$1: $2 is $chars characters"
      else
        bad "$1: $2 is $chars characters (Copilot limit 30000). Shorten the stub"
      fi ;;
    *.toml)
      for key in name description developer_instructions; do
        if grep -q "^[[:space:]]*${key}[[:space:]]*=" "$root/$2"; then
          ok "$1: $2 has $key"
        else
          bad "$1: $2 lacks the key $key (Codex requires it)"
        fi
      done ;;
  esac
}

lint_agent() { # file
  a=$1
  base=$(basename -- "$a" .md)
  n=$(fm_value "$a" name)
  if [ "$n" = "$base" ]; then ok "$base: name matches file"; else bad "$base: frontmatter name is '$n'"; fi
  desc=$(fm_value "$a" description)
  if [ -n "$desc" ]; then ok "$base: description set"; else bad "$base: description missing"; fi
  if grep -q 'TODO-AIDE:' "$a"; then note "$base: agent file still has TODO-AIDE markers"; fi
  if awk 'NR == 1 { if ($0 != "---") exit 1; next } $0 == "---" { exit } /^(model|permission[a-z_]*)[ \t]*:/ { f = 1 } END { exit !f }' "$a"; then
    note "$base: frontmatter has a model or permission key. Put it in the stub"
  fi
  alines=$(wc -l < "$a" | tr -d ' ')
  if [ "$alines" -gt 60 ]; then note "$base: agent file has $alines lines (keep it under 60)"; fi
  if ! grep -qi 'you are a subagent' "$a"; then note "$base: no main-or-subagent block (phrase: you are a subagent)"; fi
  case $base in
    aide-creator-*)
      if ! grep -q 'aide-manage-common' "$a"; then note "$base: does not name aide-manage-common"; fi ;;
  esac
  if grep -q 'AGENTS\.md\|skills/aide-assistant' "$a"; then
    ok "$base: reaches the shared rules"
  else
    bad "$base: agent file does not mention AGENTS.md or the aide-assistant skill"
  fi
  # Every .agents/... path in the agent file must exist. A handoff may not exist yet.
  grep -o '\.agents/[A-Za-z0-9_./-]*' "$a" | sed 's/[.]*$//' | sort -u > "$tmp" || true
  while IFS= read -r p; do
    case $p in *-handoff.md|.agents/|*NAME*) continue ;; esac
    if [ -e "$root/$p" ]; then ok "$base: $p exists"; else bad "$base: refers to a missing path: $p"; fi
  done < "$tmp"
  for stub in ".opencode/agents/$base.md" ".claude/agents/$base.md" \
              ".codex/agents/$base.toml" ".github/agents/$base.agent.md"; do
    if [ ! -f "$root/$stub" ]; then
      if [ "$strict" -eq 1 ]; then bad "$base: stub missing: $stub"; else note "$base: stub missing: $stub"; fi
    elif grep -qF -- "/.agents/agents/$base.md" "$root/$stub"; then
      ok "$base: $stub points to the agent file"
      check_stub_format "$base" "$stub"
    else
      bad "$base: $stub does not point to /.agents/agents/$base.md"
    fi
  done
  for pf in "$a" "$root/.opencode/agents/$base.md" "$root/.claude/agents/$base.md" \
            "$root/.codex/agents/$base.toml" "$root/.github/agents/$base.agent.md"; do
    if [ -f "$pf" ] && grep -q '{{[A-Z_]*}}' "$pf"; then note "$base: ${pf#"$root"/} still has a {{PLACEHOLDER}}"; fi
  done
  check_handoff "$base"
}

check_templates() {
  for t in agent.md stub-opencode.md stub-claude.md stub-codex.toml stub-copilot.md; do
    if [ -f "$TPL_DIR/$t" ]; then ok "template exists: $t"; else note "template missing: $TPL_DIR/$t"; fi
  done
}

main() {
  root=/workspace
  while [ $# -gt 0 ]; do
    case $1 in
      -h|--help) usage; return 0 ;;
      --strict) strict=1; shift ;;
      --verbose) verbose=1; shift ;;
      --root)
        [ $# -ge 2 ] || usage_error "missing value for --root"
        root=$2; shift 2 ;;
      --root=*) root=${1#*=}; shift ;;
      --) shift; break ;;
      -*) usage_error "unknown option: $1" ;;
      *) break ;;
    esac
  done
  adir="$root/.agents/agents"
  [ -d "$adir" ] || usage_error "not found: $adir"

  tmp=$(mktemp) || exit 1
  trap 'rm -f "$tmp"' EXIT

  count=0
  check_templates
  if [ $# -eq 0 ]; then
    for a in "$root"/.agents/aide-*.md; do
      [ -f "$a" ] || continue
      bad "$(basename -- "$a" .md): agent file is in the wrong place. Move it to .agents/agents/"
    done
    check_handoffs
    check_entry_points
    for a in "$adir"/aide-*.md; do
      [ -f "$a" ] || continue
      case $a in *-handoff.md) continue ;; esac
      lint_agent "$a"
      count=$((count + 1))
    done
  else
    for x in "$@"; do
      case $x in aide-*) s=$x ;; *) s="aide-$x" ;; esac
      case $s in */*|*..*|*-handoff) usage_error "bad agent name: $x" ;; esac
      if [ -f "$adir/$s.md" ]; then
        lint_agent "$adir/$s.md"
        count=$((count + 1))
      else
        bad "$s: agent file not found: .agents/agents/$s.md"
      fi
    done
  fi
  printf 'checked=%s fail=%s warn=%s\n' "$count" "$fail" "$warn"
  [ "$fail" -eq 0 ]
}

main "$@"
