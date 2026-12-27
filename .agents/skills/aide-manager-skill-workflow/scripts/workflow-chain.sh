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

# A step line is "NUM. text": NUM is N, N.M or N.M.K.

# Awk code: key(NUM) makes a string that sorts as the numbers do (2 < 2.1 < 2.1.1 < 2.2 < 2.10 < 3).
WF_AWK_LIB='function key(n,   a, k, i, s) {
  k = split(n, a, "."); s = ""
  for (i = 1; i <= k; i++) s = s sprintf("%06d", a[i])
  return s
}'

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
  awk '/^[0-9]+(\.[0-9]+)*\. [^ ]/ { n = $1; sub(/\.$/, "", n); print n }' "$1"
}
