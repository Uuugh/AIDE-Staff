#!/bin/sh
# workflow-tree.sh - show and change the numbered steps of the workflow hierarchy (D177).
# Part of aide-manager-skill-workflow. Shell: POSIX sh. Needs: awk, sed, sort, diff, cmp, cp, mv, mktemp.
# shellcheck disable=SC2154 # the aide_ variables come from paths.sh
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
Read-only:
  chain NAME                  The workflow files of NAME, top first, one path per line.
  show NAME                   The steps of the whole chain of NAME in number order:
                              NUMBER, tab, owner, tab, text. A flat (old format) file is skipped.
Changing (a dry run unless --apply is given; the dry run prints the diff and changes nothing):
  renumber NAME OLD NEW [--apply]
                              Step OLD of NAME becomes NEW, with the same parent. Every number
                              OLD.x in NAME and in each skill below NAME becomes NEW.x, and each
                              "step OLD" in the text of those files becomes "step NEW".
                              Refused when NEW is used, or when the order would break.
  insert NAME NUM --text TEXT [--apply]
                              Add step NUM to NAME. The steps from NUM on, with the same parent,
                              move up by one, each in the file that owns it, with their children.
  remove NAME NUM [--apply]
                              Delete step NUM of NAME and close the gap. Refused, with a list,
                              when a step or a "step NUM" reference still uses NUM (orphans).
Exit: 0 ok, 1 refused or a problem, 2 usage error.
A reference is the text "step N" or "steps N" with a step number.
EOF2
}

# usage_error: print a message and the help, then stop with exit code 2.
usage_error() { printf 'workflow-tree.sh: %s\n' "$*" >&2; usage >&2; exit 2; }
# die: print a message and stop with exit code 1.
die() { printf 'workflow-tree.sh: %s\n' "$*" >&2; exit 1; }

# entry_of NAME: top is written "."; any other name must be a skill folder.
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

# visible NAME: the usable entries of the chain of NAME and of every skill below NAME.
visible() {
  for e in $(wf_chain "$skills" "$1") $(wf_descendants "$skills" "$1"); do
    usable "$e" && printf '%s\n' "$e"
  done
  return 0
}

# below NAME: the usable entries of NAME and of every skill below NAME.
below() {
  for e in "$1" $(wf_descendants "$skills" "$1"); do
    usable "$e" && printf '%s\n' "$e"
  done
  return 0
}

# has_step FILE NUM: succeed when FILE has the step NUM.
has_step() {
  wf_numbers "$1" | grep -qxF -- "$2"
}

# ordered FILE: succeed when the step numbers of FILE rise, with none twice.
ordered() {
  awk "$WF_AWK_LIB"'
    /^[0-9]+(\.[0-9]+)*\. [^ ]/ { n = $1; sub(/\.$/, "", n); k = key(n); if (seen && k <= last) bad = 1; last = k; seen = 1 }
    END { exit bad }' "$1"
}

# map_file FILE OLD NEW: change OLD and OLD.x to NEW and NEW.x in the numbers and in the "step N" text.
map_file() {
  tmp=$(mktemp)
  awk -v old="$2" -v new="$3" '
    function renum(n) {
      if (n == old) return new
      if (index(n, old ".") == 1) return new substr(n, length(old) + 1)
      return n
    }
    function fixrefs(s,   out, pre, m, p) {
      out = ""
      while (match(s, /[Ss]teps? [0-9]+(\.[0-9]+)*/)) {
        pre = substr(s, 1, RSTART - 1); m = substr(s, RSTART, RLENGTH)
        split(m, p, " ")
        out = out pre p[1] " " renum(p[2])
        s = substr(s, RSTART + RLENGTH)
      }
      return out s
    }
    {
      if (match($0, /^[0-9]+(\.[0-9]+)*\. [^ ]/)) {
        num = $1; sub(/\.$/, "", num)
        rest = substr($0, length($1) + 1)
        print renum(num) "." fixrefs(rest)
      } else print
    }' "$1" > "$tmp"
  mv "$tmp" "$1"
}

# parent_of NUM: NUM without its last part (empty for a top level number).
parent_of() {
  case $1 in
    *.*) printf '%s\n' "${1%.*}" ;;
    *) printf '\n' ;;
  esac
}

# op_renumber ENTRY OLD NEW: the work of renumber, on the scratch copy.
op_renumber() {
  oe=$1; old=$2; new=$3
  of=$(mirror_file "$oe")
  if ! { [ -f "$of" ] && has_step "$of" "$old"; }; then die "$oe has no step $old"; fi
  [ "$old" != "$new" ] || die "OLD and NEW are the same: $old"
  [ "$(parent_of "$old")" = "$(parent_of "$new")" ] || die "NEW must have the same parent as OLD ($old, $new)"
  # NEW must be free in every file that shares a chain with a file that changes.
  for e in $(visible "$oe"); do
    clash=$(wf_numbers "$(mirror_file "$e")" | awk -v n="$new" '$0 == n || index($0, n ".") == 1 { print; exit }')
    [ -z "$clash" ] || die "step $new is in use ($e has $clash); renumber that step first"
  done
  for e in $(below "$oe"); do
    map_file "$(mirror_file "$e")" "$old" "$new"
    ordered "$(mirror_file "$e")" || die "step $new does not keep the order of $e"
  done
}

# siblings NAME PARENT K COMPARE: print "LAST ENTRY NUMBER" for each step with parent PARENT whose last
# part is >= K (COMPARE ge) or > K (COMPARE gt), in the files that NAME shares a chain with.
siblings() {
  for e in $(visible "$1"); do
    wf_numbers "$(mirror_file "$e")" | awk -v e="$e" -v p="$2" -v k="$3" -v c="$4" '
      { n = $0; i = n; sub(/.*\./, "", i); q = n; if (q ~ /\./) sub(/\.[0-9]+$/, "", q); else q = ""
        if (q == p && ((c == "ge" && i + 0 >= k + 0) || (c == "gt" && i + 0 > k + 0))) print i, e, n }'
  done
}

# report: print the diff of each changed file; with apply=yes copy the changed files back.
report() {
  nfiles=0
  for e in . $(wf_all_skills "$skills"); do
    real=$skills/$(wf_rel "$e"); mir=$(mirror_file "$e")
    [ -f "$mir" ] || continue
    cmp -s "$real" "$mir" && continue
    [ -f "$real" ] || real=/dev/null
    nfiles=$((nfiles + 1))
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

# cmd_chain: the chain command: list the workflow files of a skill.
cmd_chain() {
  e=$(entry_of "$1")
  for c in $(wf_chain "$skills" "$e"); do
    [ -f "$skills/$(wf_rel "$c")" ] && printf '%s\n' ".agents/skills/$(wf_rel "$c")"
  done
  return 0
}

# cmd_show: the show command: print the steps of the chain in number order.
cmd_show() {
  e=$(entry_of "$1")
  for c in $(wf_chain "$skills" "$e"); do
    f=$skills/$(wf_rel "$c")
    [ -f "$f" ] || continue
    if wf_is_flat "$f"; then printf 'workflow-tree: skipped flat file of %s\n' "$c" >&2; continue; fi
    awk -v o="$c" '/^[0-9]+(\.[0-9]+)*\. [^ ]/ { n = $1; sub(/\.$/, "", n); t = substr($0, length($1) + 2); print n "\t" o "\t" t }' "$f"
  done | awk "$WF_AWK_LIB"'{ print key($1) "\t" $0 }' | sort -t "$(printf '\t')" -k1,1 | cut -f2-
}

# cmd_renumber: the renumber command.
cmd_renumber() {
  ent=$(entry_of "$1")
  make_mirror
  op_renumber "$ent" "$2" "$3"
  report
}

# cmd_insert: the insert command.
cmd_insert() {
  ent=$(entry_of "$1"); num=$2
  make_mirror
  f=$(mirror_file "$ent")
  [ -f "$f" ] || { mkdir -p "$(dirname -- "$f")"; : > "$f"; }
  ! wf_is_flat "$f" || die "$ent has a flat (old format) workflow.txt; move it first"
  par=$(parent_of "$num"); k=${num##*.}
  # The parent step must exist in the chain, except for a top level number in the top file.
  if [ -n "$par" ]; then
    found=no
    for c in $(wf_chain "$skills" "$ent"); do
      usable "$c" && has_step "$(mirror_file "$c")" "$par" && found=yes
    done
    [ "$found" = yes ] || die "parent step $par is not in the chain of $ent"
  else
    [ "$ent" = . ] || die "only the top file has top level numbers; use $num under a parent step"
  fi
  # Move the later siblings up by one, the highest first, each in the file that owns it.
  siblings "$ent" "$par" "$k" ge | sort -rn | while read -r _ owner n; do
    op_renumber "$owner" "$n" "${par:+$par.}$(( ${n##*.} + 1 ))"
  done
  # Put the new step where its number belongs. The text goes in through the environment.
  tmp=$(mktemp)
  N=$num T=$text awk "$WF_AWK_LIB"'
    BEGIN { n = ENVIRON["N"]; t = ENVIRON["T"]; nk = key(n); done = 0 }
    /^[0-9]+(\.[0-9]+)*\. [^ ]/ { m = $1; sub(/\.$/, "", m); if (!done && key(m) > nk) { print n ". " t; done = 1 } }
    { print }
    END { if (!done) print n ". " t }' "$f" > "$tmp"
  mv "$tmp" "$f"
  ordered "$f" || die "step $num does not keep the order of $ent"
  report
}

# cmd_remove: the remove command.
cmd_remove() {
  ent=$(entry_of "$1"); num=$2
  make_mirror
  f=$(mirror_file "$ent")
  if ! { [ -f "$f" ] && has_step "$f" "$num"; }; then die "$ent has no step $num"; fi
  # Steps below NUM, in NAME or in a skill below NAME, are orphans when NUM goes.
  for c in $(below "$ent"); do
    wf_numbers "$(mirror_file "$c")" | awk -v n="$num" -v c="$c" 'index($0, n ".") == 1 { print "ORPHAN step " $0 " in " c }'
  done > "$W/problems"
  # A "step NUM" reference in those files is left without a target.
  for c in $(below "$ent"); do
    awk -v n="$num" -v c="$c" '
      /^[0-9]+(\.[0-9]+)*\. [^ ]/ { me = $1; sub(/\.$/, "", me) }
      { s = $0
        while (match(s, /[Ss]teps? [0-9]+(\.[0-9]+)*/)) {
          split(substr(s, RSTART, RLENGTH), p, " ")
          if (p[2] == n || index(p[2], n ".") == 1) print "REF step " p[2] " in the text of step " me " of " c
          s = substr(s, RSTART + RLENGTH)
        } }' "$(mirror_file "$c")"
  done >> "$W/problems"
  if [ -s "$W/problems" ]; then
    cat "$W/problems"
    printf 'workflow-tree: remove refused: %s use of step %s remains; fix them first\n' "$(wc -l < "$W/problems" | tr -d ' ')" "$num"
    exit 1
  fi
  tmp=$(mktemp)
  awk -v n="$num" '/^[0-9]+(\.[0-9]+)*\. [^ ]/ { m = $1; sub(/\.$/, "", m); if (m == n) next } { print }' "$f" > "$tmp"
  mv "$tmp" "$f"
  par=$(parent_of "$num"); k=${num##*.}
  siblings "$ent" "$par" "$k" gt | sort -n | while read -r _ owner n; do
    op_renumber "$owner" "$n" "${par:+$par.}$(( ${n##*.} - 1 ))"
  done
  report
}

# main: read the options, then run the command.
main() {
  root=$aide_root
  apply=no
  text=''
  while [ $# -gt 0 ]; do
    case $1 in
      -h|--help) usage; exit 0 ;;
      --root) [ $# -ge 2 ] || usage_error "--root needs a value"; root=$2; shift 2 ;;
      --apply) apply=yes; shift ;;
      --text) [ $# -ge 2 ] || usage_error "--text needs a value"; text=$2; shift 2 ;;
      --) shift; break ;;
      -*) usage_error "unknown option: $1" ;;
      *) break ;;
    esac
  done
  # Options may also follow the command words.
  [ $# -ge 1 ] || usage_error "give a command"
  command=$1; shift
  args=''
  while [ $# -gt 0 ]; do
    case $1 in
      --apply) apply=yes ;;
      --text) [ $# -ge 2 ] || usage_error "--text needs a value"; text=$2; shift ;;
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
  num_re='^[0-9]+(\.[0-9]+)*$'
  case $command in
    chain) [ $# -eq 1 ] || usage_error "chain NAME"; cmd_chain "$1" ;;
    show) [ $# -eq 1 ] || usage_error "show NAME"; cmd_show "$1" ;;
    renumber)
      [ $# -eq 3 ] || usage_error "renumber NAME OLD NEW"
      printf '%s\n%s\n' "$2" "$3" | grep -Eq "$num_re" || usage_error "OLD and NEW must be step numbers"
      [ "$(printf '%s\n%s\n' "$2" "$3" | grep -Ecx "$num_re")" -eq 2 ] || usage_error "OLD and NEW must be step numbers"
      cmd_renumber "$1" "$2" "$3" ;;
    insert)
      [ $# -eq 2 ] || usage_error "insert NAME NUM --text TEXT"
      printf '%s\n' "$2" | grep -Eqx "$num_re" || usage_error "NUM must be a step number"
      [ -n "$text" ] || usage_error "insert needs --text"
      cmd_insert "$1" "$2" ;;
    remove)
      [ $# -eq 2 ] || usage_error "remove NAME NUM"
      printf '%s\n' "$2" | grep -Eqx "$num_re" || usage_error "NUM must be a step number"
      cmd_remove "$1" "$2" ;;
    *) usage_error "unknown command: $command" ;;
  esac
}

main "$@"
