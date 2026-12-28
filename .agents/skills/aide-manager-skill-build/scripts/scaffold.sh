#!/bin/sh
# shellcheck disable=SC2154 # the aide_ variables come from paths.sh
# scaffold.sh - create an aide- skill or agent skeleton (aide-manager-skill-build).
# Shell: POSIX sh. Needs: awk, sed, tr, mkdir, mv, cat, dirname. Uses stubs.sh for agents.
set -eu
# shellcheck source=/dev/null
. "$(dirname -- "$0")/../../aide-core/scripts/paths.sh"

SELF_DIR=$(cd -- "$(dirname -- "$0")" && pwd)

usage() {
  cat <<'EOF'
Usage:
  scaffold.sh [--root DIR] skill NAME DESCRIPTION
  scaffold.sh [--root DIR] [--mode MODE] agent NAME DESCRIPTION
NAME is "aide-" followed by words of letters, digits and single underscores (R262).
DESCRIPTION is one line. For a skill it is the trigger text.
skill  creates DIR/.agents/skills/NAME/SKILL.md and a stub workflow.txt beside it
       (template: aide-manager-skill-workflow/templates/workflow.txt)
agent  creates DIR/.agents/agents/NAME.md, then runs stubs.sh to create the four tool stubs.
       --mode is passed to stubs.sh (primary, subagent or all).
The files contain TODO-AIDE markers. Replace them. lint-all.sh warns while any remain.
Nothing is overwritten. If the target file exists, nothing is written and the exit code is 1.
Default DIR: the office root.
Exit: 0 ok, 1 runtime failure, 2 usage error.
EOF
}

usage_error() { printf 'scaffold.sh: %s\n' "$*" >&2; usage >&2; exit 2; }
die() { printf 'scaffold.sh: %s\n' "$*" >&2; exit 1; }

# R262 name pattern, same as the name-levels checks.
W='[A-Za-z0-9]+(_[A-Za-z0-9]+)*'
name_pattern() {
  if [ "$kind" = agent ]; then printf '^aide-%s$' "$W"
  else printf '^aide-%s(-skill(-%s(-%s)?)?)?$' "$W" "$W" "$W"; fi
}
valid_name() {
  [ "${#1}" -le 64 ] || return 1
  printf '%s\n' "$1" | grep -Eq "$(name_pattern)"
}

esc() { printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g'; }
sedrep() { printf '%s' "$1" | sed 's/[\\&#]/\\&/g'; }

render() { # template file; fills {{NAME}} {{TITLE}} {{DESCRIPTION}} {{ROOT}}; uses name, title, d, root
  [ -f "$1" ] || die "template not found: $1"
  sed -e "s#{{NAME}}#$(sedrep "$name")#g" -e "s#{{TITLE}}#$(sedrep "$title")#g" \
      -e "s#{{DESCRIPTION}}#$(sedrep "$d")#g" -e "s#{{ROOT}}#$(sedrep "$root")#g" "$1"
}

title_of() {
  printf '%s' "${1#aide-}" | tr '-' ' ' | awk '{ print toupper(substr($0, 1, 1)) substr($0, 2) }'
}

take() {
  if [ -z "$kind" ]; then
    kind=$1
  elif [ -z "$name" ]; then
    name=$1
  else
    desc="${desc:+$desc }$1"
  fi
}

put() { # path; content on stdin
  aide_need_writable "$1"
  mkdir -p -- "$(dirname -- "$1")" || die "cannot create the folder for $1"
  if ! { cat > "$1.new.$$" && mv -- "$1.new.$$" "$1"; }; then
    die "cannot write $1"
  fi
  printf 'created: %s\n' "$1"
}

main() {
  root=$aide_root
  mode=''
  kind=''
  name=''
  desc=''
  while [ $# -gt 0 ]; do
    case $1 in
      -h|--help) usage; return 0 ;;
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
      *) take "$1"; shift ;;
    esac
  done
  while [ $# -gt 0 ]; do take "$1"; shift; done

  case $kind in
    skill|agent) ;;
    '') usage_error "a command is required (skill|agent)" ;;
    *) usage_error "unknown command: $kind" ;;
  esac
  [ -n "$name" ] || usage_error "NAME is required"
  valid_name "$name" || usage_error "NAME must match $(name_pattern) (1-64 chars, a-z 0-9, one word per level)"
  [ -n "$desc" ] || usage_error "DESCRIPTION is required"
  oneline=$(printf '%s' "$desc" | tr -d '\r\n')
  [ "$oneline" = "$desc" ] || usage_error "DESCRIPTION must be one line"
  [ -d "$root" ] || die "folder not found: $root"

  d=$(esc "$desc")
  title=$(title_of "$name")

  if [ "$kind" = skill ]; then
    target="$root/.agents/skills/$name/SKILL.md"
    [ ! -e "$target" ] || die "already exists: $target (nothing was written)"
    tpl=$SELF_DIR/../../aide-manager-skill-build-skill/templates/SKILL.md
    [ -f "$tpl" ] || die "template not found: $tpl"
    render "$tpl" | put "$target"
    wtpl=$SELF_DIR/../../aide-manager-skill-workflow/templates/workflow.txt
    [ -f "$wtpl" ] || die "template not found: $wtpl"
    render "$wtpl" | put "$root/.agents/skills/$name/workflow.txt"
  else
    target="$root/.agents/agents/$name.md"
    [ ! -e "$target" ] || die "already exists: $target (nothing was written)"
    mkdir -p -- "$root/.agents" || die "cannot create $root/.agents"
    tpl=$SELF_DIR/../../aide-manager-skill-build-agent/templates/agent.md
    [ -f "$tpl" ] || die "template not found: $tpl"
    render "$tpl" | put "$target"
    stubs=$SELF_DIR/../../aide-manager-skill-build-agent/scripts/stubs.sh
    [ -f "$stubs" ] || die "stubs.sh not found: $stubs"
    if [ -n "$mode" ]; then
      sh "$stubs" --root "$root" --mode "$mode" "$name"
    else
      sh "$stubs" --root "$root" "$name"
    fi
  fi
  printf 'next: replace each TODO-AIDE marker, then run lint-all.sh\n'
}

main "$@"
