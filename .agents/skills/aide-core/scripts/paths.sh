#!/bin/sh
# paths.sh - the one place that resolves AIDE locations. Source it; do not run it.
# Shell: POSIX sh. The caller must be a script in SKILLS/NAME/scripts/ of the office.
# Order per location: the AIDE_* variable, the new layout under HOME, the old layout.
# shellcheck shell=sh disable=SC2034

aide_old=/workspace

# The office root: the folder that holds AGENTS.md and .agents, found from the caller.
aide_root=${AIDE_OFFICE:-$(CDPATH='' cd -- "$(dirname -- "$0")/../../../.." && pwd)}

if [ -n "${AIDE_DELIVERABLES_DIR:-}" ]; then aide_deliverables=$AIDE_DELIVERABLES_DIR
elif [ -d "$HOME/projects/deliverables" ]; then aide_deliverables=$HOME/projects/deliverables
elif [ -d "$aide_old/deliverables" ] || [ ! -d "$HOME/projects" ]; then aide_deliverables=$aide_old/deliverables
else aide_deliverables=$HOME/projects/deliverables
fi

aide_board=${AIDE_BOARD_DIR:-$aide_deliverables/board.d}

# The state folder can exist only for other files (stamp.sh), so the new place wins
# when it holds the file, or when the old place holds none.
aide_state=${AIDE_STATE_DIR:-$HOME/.local/state/aide}

aide_decisions=${AIDE_DECISIONS_FILE:-}
if [ -z "$aide_decisions" ]; then
  if [ -f "$aide_state/decisions.tsv" ] || { [ -d "$aide_state" ] && [ ! -f "$aide_root/.agents/agents/decisions.tsv" ]; }; then
    aide_decisions=$aide_state/decisions.tsv
  else
    aide_decisions=$aide_root/.agents/agents/decisions.tsv
  fi
fi

aide_has_handoff() {
  for aide_f in "$1"/*-handoff.md; do [ -f "$aide_f" ] && return 0; done
  return 1
}

aide_agents=${AIDE_AGENTS_DIR:-}
if [ -z "$aide_agents" ]; then
  if aide_has_handoff "$aide_state" || { [ -d "$aide_state" ] && ! aide_has_handoff "$aide_root/.agents/agents"; }; then
    aide_agents=$aide_state
  else
    aide_agents=$aide_root/.agents/agents
  fi
fi

# Git clones where changes are committed, one per line.
aide_sources() {
  aide_found=''
  for aide_base in "$HOME/projects" "$aide_old/repo"; do
    for aide_name in AIDE-Staff AIDE; do
      [ -d "$aide_base/$aide_name/.git" ] || continue
      printf '%s\n' "$aide_base/$aide_name"
      aide_found=1
    done
    [ -z "$aide_found" ] || return 0
  done
}

# The AIDE-Staff clone, where staff files are edited.
aide_source=$HOME/projects/AIDE-Staff
[ -d "$aide_source" ] || [ ! -d "$aide_old/repo/AIDE-Staff" ] || aide_source=$aide_old/repo/AIDE-Staff

# aide_need_writable PATH: stop when PATH, or its nearest existing parent, is read-only.
aide_need_writable() {
  aide_p=$1
  while [ ! -e "$aide_p" ]; do aide_p=$(dirname -- "$aide_p"); done
  [ -w "$aide_p" ] && return 0
  printf '%s: cannot write %s: it is read-only. Staff files are edited in the source clone %s.\n' \
    "${0##*/}" "$1" "$aide_source" >&2
  exit 1
}
