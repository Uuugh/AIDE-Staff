#!/bin/sh
# workflow-tree.sh - show and change the numbered steps of the workflow hierarchy (D177).
# Part of aide-manager-skill-workflow. Shell: POSIX sh. Needs: awk, sed, sort, diff, cmp, cp, mv, mktemp.
# shellcheck disable=SC2154,SC2046,SC2086 # aide_ variables come from paths.sh; skill names and step numbers hold no spaces
set -eu
here=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
# shellcheck source=/dev/null
. "$here/../../aide-core/scripts/paths.sh"
# shellcheck source=/dev/null
. "$here/workflow-chain.sh"

# usage: print the help text.
usage() {
  cat <<'EOF2'
Usage: workflow-tree.sh [--root DIR] COMMAND ARGS
NAME is a skill folder name, or "top" for .agents/skills/workflow.txt.
Steps are whole numbers; the run order is the number order. The top file is 1000, 2000, 3000, 4000 and
is never changed here. The level of a number is read from its trailing zeros: level 1 uses 100s (2100),
level 2 uses 10s (2110), level 3 and deeper use 1s (2111). The parent of 2170 is 2100, then 2000.
Read-only:
  chain NAME                  The workflow files of NAME, top first, one path per line.
  show NAME                   The steps of the whole chain of NAME in number order:
                              number, tab, owner, tab, text. A flat (old format) file is skipped.
Changing (a dry run unless --apply is given; the dry run prints the diff and changes nothing):
  insert NAME --after P --text TEXT [--apply]
                              Add a step to NAME right after step P of its chain: the number is P plus one
                              step of NAME's level (after 2100: 2110 at level 2). When that number is used,
                              the steps from it on, with their sub steps and each "step N" in the text of the
                              skills below the same level 1 skill, move up by one step of the level. Every
                              changed number is printed. Refused when a step would leave the gap of its parent
                              (the gap is full).
  renumber NAME OLD NEW [--apply]
                              Step OLD of NAME, with its sub steps, becomes NEW. NEW has the same level and
                              parent. Refused when NEW is used, or when a step lies between (the order
                              must stay). "step OLD" in the text becomes "step NEW".
  remove NAME NUM [--apply]   Delete step NUM of NAME. Refused, with a list, while a sub step of NUM or a
                              "step NUM" reference remains.
Exit: 0 ok, 1 refused or a problem, 2 usage error.
A reference is the text "step N" or "steps N" with a step number.
EOF2
}

# usage_error: print a message and the help, then stop with exit code 2.
usage_error() { printf 'workflow-tree.sh: %s\n' "$*" >&2; usage >&2; exit 2; }
# die: print a message and stop with exit code 1.
die() { printf 'workflow-tree.sh: %s\n' "$*" >&2; exit 1; }

# entry_of: top is written "."; any other name must be a skill folder.
entry_of() {
  case $1 in
    top|.) printf '.\n' ;;
    */*|*..*|'') usage_error "bad name: $1" ;;
    *) [ -f "$skills/$1/SKILL.md" ] || usage_error "no such skill: $1"; printf '%s\n' "$1" ;;
  esac
}

# mirror_file ENTRY: the workflow file of ENTRY in the scratch copy.
mirror_file() { printf '%s/%s\n' "$W" "$(wf_rel "$1")"; }

# usable ENTRY: succeed when ENTRY has a workflow file in the new format.
usable() {
  [ -f "$(mirror_file "$1")" ] && ! wf_is_flat "$(mirror_file "$1")"
}

# make_mirror: copy each workflow file to a scratch folder. The operations change only the copy.
make_mirror() {
  W=$(mktemp -d)
  for e in . $(wf_all_skills "$skills"); do
    src=$skills/$(wf_rel "$e")
    [ -f "$src" ] || continue
    mkdir -p "$W/$(dirname -- "$(wf_rel "$e")")"
    cp "$src" "$W/$(wf_rel "$e")"
  done
}

# chain_entries ENTRY: the usable entries of the chain of ENTRY, top first, ENTRY included.
chain_entries() {
  for e in $(wf_chain "$skills" "$1"); do
    usable "$e" && printf '%s\n' "$e"
  done
  return 0
}

# below ENTRY: the usable entries of ENTRY and of every skill below ENTRY.
below() {
  for e in "$1" $(wf_descendants "$skills" "$1"); do
    usable "$e" && printf '%s\n' "$e"
  done
  return 0
}

# numbers_of ENTRIES...: the step numbers of each given entry, one per line.
numbers_of() {
  for e in "$@"; do wf_numbers "$(mirror_file "$e")"; done
}

# has_step FILE NUM: succeed when FILE has the step NUM.
has_step() {
  wf_numbers "$1" | grep -qxF -- "$2"
}

# ordered FILE: succeed when the step numbers of FILE rise, with none twice.
ordered() {
  awk '/^[0-9]+\. [^ ]/ { n = $1; sub(/\.$/, "", n); n += 0; if (seen && n <= last) bad = 1; last = n; seen = 1 } END { exit bad }' "$1"
}

# map_file FILE PAIRS NUMBERS: PAIRS is "old=new old=new". Each step number in PAIRS changes when NUMBERS
# is yes. Each "step N" in the text changes the same way.
map_file() {
  tmp=$(mktemp)
  awk -v pairs="$2" -v nums="$3" '
    BEGIN { k = split(pairs, p, " "); for (i = 1; i <= k; i++) { split(p[i], q, "="); m[q[1]] = q[2] } }
    function fixrefs(s,   out, pre, t, w) {
      out = ""
      while (match(s, /[Ss]teps? [0-9]+/)) {
        pre = substr(s, 1, RSTART - 1); t = substr(s, RSTART, RLENGTH)
        split(t, w, " ")
        out = out pre w[1] " " ((w[2] in m) ? m[w[2]] : w[2])
        s = substr(s, RSTART + RLENGTH)
      }
      return out s
    }
    {
      if (match($0, /^[0-9]+\. [^ ]/)) {
        num = $1; sub(/\.$/, "", num)
        rest = substr($0, length($1) + 1)
        if (nums == "yes" && (num in m)) num = m[num]
        print num "." fixrefs(rest)
      } else print
    }' "$1" > "$tmp"
  mv "$tmp" "$1"
}

# group_of ENTRY: the level 1 skill above ENTRY (ENTRY itself at level 1): the skills below it share numbers.
group_of() {
  set -- $(wf_chain "$skills" "$1")
  [ $# -ge 2 ] || die "the top file is fixed; it is not changed here"
  printf '%s\n' "$2"
}

# report: print the diff of each changed file; with apply=yes copy the changed files back.
report() {
  nfiles=0
  for e in . $(wf_all_skills "$skills"); do
    real=$skills/$(wf_rel "$e"); mir=$(mirror_file "$e")
    [ -f "$mir" ] || continue
    cmp -s "$real" "$mir" && continue
    nfiles=$((nfiles + 1))
    [ -f "$real" ] || real=/dev/null
    diff -u -L "a/$(wf_rel "$e")" -L "b/$(wf_rel "$e")" "$real" "$mir" || true
    if [ "$apply" = yes ]; then
      dest=$skills/$(wf_rel "$e")
      mkdir -p "$(dirname -- "$dest")"
      cp "$mir" "$dest.tmp.$$" && mv "$dest.tmp.$$" "$dest"
    fi
  done
  if [ "$nfiles" -eq 0 ]; then echo "workflow-tree: no change"
  elif [ "$apply" = yes ]; then echo "workflow-tree: changed $nfiles file(s)"
  else echo "workflow-tree: dry run, $nfiles file(s) would change; add --apply"
  fi
}

# cmd_chain: list the workflow files of a skill.
cmd_chain() {
  ent=$(entry_of "$1")
  for c in $(wf_chain "$skills" "$ent"); do
    [ -f "$skills/$(wf_rel "$c")" ] && printf '%s\n' ".agents/skills/$(wf_rel "$c")"
  done
  return 0
}

# cmd_show: print the steps of the chain in number order.
cmd_show() {
  ent=$(entry_of "$1")
  for c in $(wf_chain "$skills" "$ent"); do
    f=$skills/$(wf_rel "$c")
    [ -f "$f" ] || continue
    if wf_is_flat "$f"; then printf 'workflow-tree: skipped flat file of %s\n' "$c" >&2; continue; fi
    awk -v o="$c" '/^[0-9]+\. [^ ]/ { n = $1; sub(/\.$/, "", n); print n "\t" o "\t" substr($0, length($1) + 2) }' "$f"
  done | sort -n -t "$(printf '\t')" -k1,1
}

# domain_numbers GROUP: every step number of the files below GROUP, one per line.
domain_numbers() {
  numbers_of $(below "$1")
}

# size_of NUM: the size of the block of NUM, read from its trailing zeros: 1000, 100, 10 or 1.
size_of() {
  awk -v n="$1" 'BEGIN { if (n % 1000 == 0) print 1000; else if (n % 100 == 0) print 100; else if (n % 10 == 0) print 10; else print 1 }'
}

# cmd_renumber: the renumber command.
cmd_renumber() {
  ent=$(entry_of "$1"); old=$2; new=$3
  group=$(group_of "$ent")
  make_mirror
  of=$(mirror_file "$ent")
  if ! { [ -f "$of" ] && has_step "$of" "$old"; }; then die "$ent has no step $old"; fi
  [ "$old" != "$new" ] || die "OLD and NEW are the same: $old"
  sz=$(size_of "$old")
  [ "$sz" -lt 1000 ] || die "step $old is a top step, which is fixed"
  [ "$(size_of "$new")" = "$sz" ] || die "step $new is not a number of the level of step $old (its step is $sz)"
  psz=$((sz * 10))
  [ $((old / psz)) -eq $((new / psz)) ] || die "step $new has another parent than step $old; the parent is the number rounded down to $psz"
  # NEW must be free, and no other step may lie between the two blocks, so the order stays.
  { domain_numbers "$group"; numbers_of $(chain_entries "$ent"); } | sort -u | awk -v o="$old" -v n="$new" -v z="$sz" '
    function inblock(v, b) { return v >= b && v < b + z }
    BEGIN { lo = (o < n) ? o : n; hi = ((o < n) ? n : o) + z }
    { v = $1 + 0
      if (inblock(v, o)) next
      if (inblock(v, n)) { print "in use " v; exit }
      if (v >= lo && v < hi) { print "between " v; exit } }' > "$W/why"
  case $(cat "$W/why") in
    "in use "*) die "step $new is in use; choose a free number" ;;
    "between "*) die "step $new would pass step $(cut -d' ' -f2 "$W/why"); the order must stay" ;;
  esac
  # The block of OLD moves to NEW with its sub steps, in every skill below the group.
  pairs=$(domain_numbers "$group" | sort -u | awk -v o="$old" -v n="$new" -v z="$sz" '$1 + 0 >= o && $1 + 0 < o + z { printf "%d=%d ", $1, $1 - o + n }')
  for pair in $pairs; do printf 'workflow-tree: changed number: %s -> %s\n' "${pair%%=*}" "${pair##*=}"; done
  for e in $(below "$group"); do map_file "$(mirror_file "$e")" "$pairs" yes; done
  ordered "$of" || die "step $new does not keep the order of $ent"
  report
}

# cmd_insert: the insert command.
cmd_insert() {
  ent=$(entry_of "$1"); after=$2
  group=$(group_of "$ent")
  make_mirror
  f=$(mirror_file "$ent")
  [ -f "$f" ] || { mkdir -p "$(dirname -- "$f")"; : > "$f"; }
  ! wf_is_flat "$f" || die "$ent has a flat (old format) workflow.txt; move it first"
  # The step to follow must be in this skill or in a workflow above it.
  numbers_of $(chain_entries "$ent") | grep -qxF -- "$after" || die "step $after is not in the chain of $ent"
  depth=$(wf_depth "$skills" "$ent")
  unit=$(wf_unit "$depth")
  pu=$(wf_parent_unit "$depth")
  new=$((after + unit))
  # The new step must stay in the gap of the parent of the step it follows.
  [ $((new / pu)) -eq $((after / pu)) ] || die "the gap of step $((after / pu * pu)) is full: step $new would leave it"
  # All numbers that a step of this chain may not take: the chain above, this skill and the skills below it.
  { numbers_of $(chain_entries "$ent"); numbers_of $(below "$ent"); } | sort -u > "$W/used"
  if grep -qxF -- "$new" "$W/used"; then
    # The number is used. Each block [x, x + unit) that holds a used number moves up by one unit, with its sub
    # steps, so a step keeps its parent. The blocks run on from the new number until one is empty.
    domain_numbers "$group" | sort -u > "$W/all"
    pairs=$(awk -v s="$new" -v u="$unit" -v p="$pu" '
      { n++; used[n] = $1 + 0 }
      END {
        x = s
        while (1) {
          found = 0
          for (i = 1; i <= n; i++) if (used[i] >= x && used[i] < x + u) {
            if (int((used[i] + u) / p) != int(used[i] / p)) { print "FULL " int(used[i] / p) * p; full = 1; exit }
            out = out sprintf("%d=%d ", used[i], used[i] + u); found = 1
          }
          if (!found) break
          x += u
        }
      }
      END { if (!full) print out }' "$W/all")
    case $pairs in
      FULL*) die "the gap of step ${pairs#FULL } is full: the steps cannot move up one more" ;;
    esac
    for pair in $pairs; do printf 'workflow-tree: changed number: %s -> %s\n' "${pair%%=*}" "${pair##*=}"; done
    for e in $(below "$group"); do map_file "$(mirror_file "$e")" "$pairs" yes; done
  fi
  # Put the new step where its number belongs. The text goes in through the environment.
  tmp=$(mktemp)
  N=$new T=$text awk '
    BEGIN { n = ENVIRON["N"] + 0; t = ENVIRON["T"]; done = 0 }
    /^[0-9]+\. [^ ]/ { m = $1; sub(/\.$/, "", m); if (!done && m + 0 > n) { print ENVIRON["N"] ". " t; done = 1 } }
    { print }
    END { if (!done) print ENVIRON["N"] ". " t }' "$f" > "$tmp"
  mv "$tmp" "$f"
  ordered "$f" || die "step $new does not keep the order of $ent"
  printf 'workflow-tree: new step %s in %s\n' "$new" "$ent"
  report
}

# cmd_remove: the remove command.
cmd_remove() {
  ent=$(entry_of "$1"); num=$2
  group_of "$ent" >/dev/null
  make_mirror
  f=$(mirror_file "$ent")
  if ! { [ -f "$f" ] && has_step "$f" "$num"; }; then die "$ent has no step $num"; fi
  sz=$(size_of "$num")
  [ "$sz" -lt 1000 ] || die "step $num is a top step, which is fixed"
  # The sub steps of NUM are the numbers in its block.
  for c in $(below "$ent"); do
    wf_numbers "$(mirror_file "$c")" | awk -v a="$num" -v z="$sz" -v c="$c" '$1 + 0 > a && $1 + 0 < a + z { print "SUB step " $1 " in " c }'
  done > "$W/problems"
  # A "step NUM" reference in those files is left without a target.
  for c in $(below "$ent"); do
    awk -v n="$num" -v c="$c" '
      /^[0-9]+\. [^ ]/ { me = $1; sub(/\.$/, "", me) }
      { s = $0
        while (match(s, /[Ss]teps? [0-9]+/)) {
          split(substr(s, RSTART, RLENGTH), p, " ")
          if (p[2] == n && me != n) print "REF step " p[2] " in the text of step " me " of " c
          s = substr(s, RSTART + RLENGTH)
        } }' "$(mirror_file "$c")"
  done >> "$W/problems"
  if [ -s "$W/problems" ]; then
    cat "$W/problems"
    printf 'workflow-tree: remove refused: %s use of step %s remains; fix them first\n' "$(wc -l < "$W/problems" | tr -d ' ')" "$num"
    exit 1
  fi
  tmp=$(mktemp)
  awk -v n="$num" '/^[0-9]+\. [^ ]/ { m = $1; sub(/\.$/, "", m); if (m == n) next } { print }' "$f" > "$tmp"
  mv "$tmp" "$f"
  report
}

# main: read the options, then run the command.
main() {
  root=$aide_root
  apply=no
  text=''
  after=''
  while [ $# -gt 0 ]; do
    case $1 in
      -h|--help) usage; exit 0 ;;
      --root) [ $# -ge 2 ] || usage_error "--root needs a value"; root=$2; shift 2 ;;
      --) shift; break ;;
      -*) usage_error "unknown option: $1" ;;
      *) break ;;
    esac
  done
  [ $# -ge 1 ] || usage_error "give a command"
  command=$1; shift
  args=''
  while [ $# -gt 0 ]; do
    case $1 in
      --apply) apply=yes ;;
      --text) [ $# -ge 2 ] || usage_error "--text needs a value"; text=$2; shift ;;
      --after) [ $# -ge 2 ] || usage_error "--after needs a value"; after=$2; shift ;;
      -*) usage_error "unknown option: $1" ;;
      *) args="$args $1" ;;
    esac
    shift
  done
  # shellcheck disable=SC2086 # the words are names and numbers with no spaces
  set -- $args
  skills=$root/.agents/skills
  [ -d "$skills" ] || usage_error "no skills folder: $skills"
  W=''
  trap '[ -z "$W" ] || rm -rf "$W"' EXIT HUP INT TERM
  num_re='^[1-9][0-9]*$'
  case $command in
    chain) [ $# -eq 1 ] || usage_error "chain NAME"; cmd_chain "$1" ;;
    show) [ $# -eq 1 ] || usage_error "show NAME"; cmd_show "$1" ;;
    renumber)
      [ $# -eq 3 ] || usage_error "renumber NAME OLD NEW"
      [ "$(printf '%s\n%s\n' "$2" "$3" | grep -Ecx "$num_re")" -eq 2 ] || usage_error "OLD and NEW must be whole step numbers"
      cmd_renumber "$1" "$2" "$3" ;;
    insert)
      [ $# -eq 1 ] || usage_error "insert NAME --after N --text TEXT"
      printf '%s\n' "$after" | grep -Eqx "$num_re" || usage_error "insert needs --after with a whole step number"
      [ -n "$text" ] || usage_error "insert needs --text"
      cmd_insert "$1" "$after" ;;
    remove)
      [ $# -eq 2 ] || usage_error "remove NAME NUM"
      printf '%s\n' "$2" | grep -Eqx "$num_re" || usage_error "NUM must be a whole step number"
      cmd_remove "$1" "$2" ;;
    *) usage_error "unknown command: $command" ;;
  esac
}

main "$@"
