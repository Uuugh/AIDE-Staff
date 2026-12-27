#!/bin/sh
# workflow-chain.sh - the one lookup of the workflow hierarchy (aide-manager-skill-workflow).
# Source it; do not run it. workflow-lint.sh and workflow-tree.sh both source it (D177).
# Shell: POSIX sh. Needs: awk, basename.
# shellcheck shell=sh disable=SC2034
#
# The hierarchy is the skill name. The top is the file SKILLS/workflow.txt, written ".".
# The parent of a skill is the nearest existing skill folder you get by dropping the last
# "-word" of its name. A name with no such folder has the top as parent. The lookup reads the
# real folders, so a rename of a skill needs no change here.

# A step line is "NUM. text". NUM is a whole number, 1 or more, with no leading zero. The run order is the
# number order (D178). The scale of a number is read from its trailing zeros, and the scale is the level:
#   top file       1000, 2000, 3000, 4000
#   level 1 skill  steps of 100 inside the gap after a top step        (2100, 2200)
#   level 2 skill  steps of 10 inside the gap after a level 1 step     (2110, 2120)
#   level 3, deeper steps of 1 inside the gap after a level 2 step     (2111, 2112)
# The parent of a number is the number rounded down to the scale above it: 2170 -> 2100 -> 2000.

# wf_parent SKILLS NAME: print the parent folder name of NAME, or "." for the top.
wf_parent() {
  wf_p=$2
  while :; do
    case $wf_p in
      *-*) wf_p=${wf_p%-*} ;;
      *) wf_p=.; break ;;
    esac
    [ -f "$1/$wf_p/SKILL.md" ] && break
  done
  printf '%s\n' "$wf_p"
}

# wf_chain SKILLS NAME: print the entries of the chain on one line, top first: ". a b NAME".
# NAME "." gives only the top. The entries need not have a workflow.txt.
wf_chain() {
  wf_c=$2
  wf_out=''
  while [ "$wf_c" != . ]; do
    wf_out="$wf_c $wf_out"
    wf_c=$(wf_parent "$1" "$wf_c")
  done
  printf '. %s\n' "$wf_out" | sed 's/ *$//'
}

# wf_all_skills SKILLS: print each skill folder name, one per line.
wf_all_skills() {
  for wf_d in "$1"/*/; do
    [ -f "${wf_d}SKILL.md" ] && basename -- "$wf_d"
  done
  return 0
}

# wf_descendants SKILLS NAME: print each skill whose chain holds NAME. NAME "." gives all skills.
wf_descendants() {
  for wf_n in $(wf_all_skills "$1"); do
    [ "$wf_n" != "$2" ] || continue
    case " $(wf_chain "$1" "$wf_n") " in
      *" $2 "*) printf '%s\n' "$wf_n" ;;
    esac
  done
  return 0
}

# wf_rel ENTRY: the path of the workflow file of ENTRY, below a skills folder.
wf_rel() {
  if [ "$1" = . ]; then printf 'workflow.txt\n'; else printf '%s/workflow.txt\n' "$1"; fi
}

# wf_is_flat FILE: succeed when FILE is in the old flat format (it has a "Workflow of" title line).
wf_is_flat() {
  grep -q '^Workflow of ' "$1"
}

# wf_numbers FILE: print the step numbers of FILE, one per line, in file order.
wf_numbers() {
  awk '/^[0-9]+\. [^ ]/ { n = $1; sub(/\.$/, "", n); print n }' "$1"
}

# wf_depth SKILLS ENTRY: the level of ENTRY in its chain: 0 for the top, 1 for a skill under the top,
# 2 for the next level, and so on. The level counts each folder of the chain, with or without a file.
wf_depth() {
  wf_n=0
  for wf_e in $(wf_chain "$1" "$2"); do wf_n=$((wf_n + 1)); done
  printf '%s\n' $((wf_n - 1))
}

# wf_unit DEPTH: the step of the numbers of a level: 1000 for the top, 100 for level 1, 10 for level 2,
# 1 for level 3 and deeper.
wf_unit() {
  case $1 in
    0) printf '1000\n' ;;
    1) printf '100\n' ;;
    2) printf '10\n' ;;
    *) printf '1\n' ;;
  esac
}

# wf_parent_unit DEPTH: the scale of the parent numbers of a level: 1000 for level 1, 100 for level 2, 10 for
# level 3 and deeper. The parent of a step is the step rounded down to this scale.
wf_parent_unit() {
  case $1 in
    1) printf '1000\n' ;;
    2) printf '100\n' ;;
    *) printf '10\n' ;;
  esac
}
