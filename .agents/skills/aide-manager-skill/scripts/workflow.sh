#!/bin/sh
# shellcheck disable=SC2154 # the aide_ variables come from paths.sh
# workflow.sh - gated build workflow of AIDE-manager: one step at a time, state per topic.
# Shell: POSIX sh. Needs: awk, grep, sed, date; shellcheck for step 5.1.
set -eu
# shellcheck source=/dev/null
. "$(dirname -- "$0")/../../aide-core/scripts/paths.sh"

HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
SKILLS=$(CDPATH='' cd -- "$HERE/../.." && pwd)
WS=$(CDPATH='' cd -- "$SKILLS/../.." && pwd)
ROOT=$aide_deliverables
REQ=$SKILLS/aide-requirements/scripts/requirements.sh
CORE=$SKILLS/aide-core/scripts
BUILD=$SKILLS/aide-manager-skill-build/scripts
LINT=$SKILLS/aide-manager-skill-build-skill/scripts/lint-all.sh
SEARCH=$SKILLS/aide-core-websearch/SKILL.md
LIB=$SKILLS/aide-core-skill-librarian/scripts/librarian.sh
STEPS='1.1 1.2 1.3 1.4 2.1 2.2 2.3 3.1 3.2 3.3 3.4 3.5 4.1 4.2 4.3 4.4 5.1 5.2 5.3 5.4 5.5'
TAB=$(printf '\t')

usage() {
  cat <<EOF
Usage:
  workflow.sh new TOPIC [--verb VERB]   a new TOPIC becomes a librarian task; use the printed id
  workflow.sh next TOPIC      print only the current step and its commands
  workflow.sh done TOPIC STEP [--evidence PATH] [--approved]
  workflow.sh status [TOPIC]
TOPIC: lowercase letters, digits and hyphens. State and artifacts:
  ROOT/aide-manager/DATE-VERB-TOPIC.d/ (a librarian task), or an existing ROOT/TOPIC.d/
ROOT: \$AIDE_DELIVERABLES_DIR, else the paths.sh default (now: $ROOT)
A relative --evidence PATH is read from TOPIC.d first, then from the current folder.
--approved records that the user said yes. Pass it only after that yes.
Exit: 0 ok, 1 refused or runtime failure, 2 usage error.
EOF
}

usage_error() { printf 'workflow.sh: %s\n' "$*" >&2; usage >&2; exit 2; }
refuse() { printf 'refused: %s\n' "$*" >&2; exit 1; }

title() {
  case $1 in
    1.1) echo 'Interview' ;;           1.2) echo 'Restate and confirm' ;;
    1.3) echo 'Add requirements' ;;    1.4) echo 'Check requirements' ;;
    2.1) echo 'Search inside' ;;       2.2) echo 'Search outside' ;;
    2.3) echo 'Add new source sites' ;; 3.1) echo 'Read candidates' ;;
    3.2) echo 'Test candidates against requirements' ;;
    3.3) echo 'Comparator and grader' ;; 3.4) echo 'Language and owner' ;;
    3.5) echo 'Baseline without the skill' ;; 4.1) echo 'Preflight' ;;
    4.2) echo 'Design the interface' ;; 4.3) echo 'Build' ;;
    4.4) echo 'Name it in the owner' ;; 5.1) echo 'Test requirements and scripts' ;;
    5.2) echo 'Run in a throwaway folder' ;; 5.3) echo 'Evals' ;;
    5.4) echo 'Lint' ;;                5.5) echo 'Commit' ;;
  esac
}

# Default evidence file in TOPIC.d; empty when the script itself is the check.
default_evidence() {
  case $1 in
    1.1) echo interview.md ;; 1.2) echo restated.md ;; 1.3) echo ids.txt ;;
    2.1) echo inside.md ;; 2.2) echo research/report.md ;; 3.1) echo candidates.md ;;
    3.2) echo comparison.md ;; 3.3) echo grading.md ;; 3.4) echo owner.md ;;
    3.5) echo baseline.md ;; 4.2) echo design.md ;; 4.3) echo build.txt ;;
    5.1) echo tests.md ;; 5.2) echo run.log ;; 5.3) echo evals.md ;;
    5.5) echo commit-message.txt ;;
  esac
}

current() {
  for s in $STEPS; do
    if ! awk -F '\t' -v s="$s" '$1 == s { f = 1 } END { exit !f }' "$STATE"; then
      printf '%s\n' "$s"
      return 0
    fi
  done
  echo end
}

# Evidence path that a finished step recorded.
recorded() { awk -F '\t' -v s="$1" '$1 == s { print $4; exit }' "$STATE"; }

# Host names with 3 or more cited ledger sources that the sources table lacks.
new_sites() {
  rep=$(recorded 2.2)
  led=$(dirname -- "$rep")/ledger.tsv
  table=$(awk '/^## /{ on = 0 } /[Ss]ources by topic/{ on = 1 } on && /^\|/' "$SEARCH" | tr '[:upper:]' '[:lower:]')
  body=$(awk '/^## Sources/{ exit } { print }' "$rep")
  while IFS="$TAB" read -r id url _; do
    case $body in *"[$id]"*) ;; *) continue ;; esac
    h=${url#*://}; h=${h%%/*}; h=${h#www.}
    printf '%s\n' "$h" | tr '[:upper:]' '[:lower:]'
  done < "$led" | sort | uniq -c | awk '$1 >= 3 { print $2 }' | while IFS= read -r h; do
    case $h in github.com) name=github ;; *) name=$h ;; esac
    case $table in *"$name"*) ;; *) printf '%s\n' "$h" ;; esac
  done
}

show_step() {
  s=$1
  printf 'Topic %s, step %s: %s\n' "$TOPIC" "$s" "$(title "$s")"
  ev=$(default_evidence "$s")
  flag=''
  case $s in
    1.1) cat <<EOF
Ask one question at a time until the purpose is clear. Build each with:
  sh $CORE/ask.sh --help
A subagent cannot ask: return the question to the caller and stop.
Write the questions and answers to the evidence file.
EOF
      ;;
    1.2) flag=' --approved'; cat <<EOF
Write the requirements and the names (the user's words) briefly to the evidence file.
Show it to the user and wait for a yes. Never assume the yes.
EOF
      ;;
    1.3) cat <<EOF
For each requirement run (skip one that exists):
  sh $REQ list --for skill      (or --for agent)
  sh $REQ add --text T --reason R --applies-to A
Write every requirement id that applies to this topic to the evidence file (R1 R2 ...).
EOF
      ;;
    1.4) echo "The script runs requirements.sh check when you run done." ;;
    2.1) sh "$CORE/components.sh" --root "$WS" > "$DIR/components.md"
      cat <<EOF
Read $DIR/components.md. Also search other scripts, skills and earlier reports in $ROOT.
Write what exists and what you can reuse to the evidence file.
EOF
      ;;
    2.2) echo "To skip, the user must say yes: start the evidence file with 'SKIPPED: reason' and add --approved."
      cat <<EOF
Load aide-researcher-skill (sources table: aide-core-websearch). Use this run folder:
  RUN=$DIR/research
Finish its report.md. The script lints it (problems=0) when you run done.
EOF
      ;;
    2.3) sites=$(new_sites)
      if [ -n "$sites" ]; then
        printf 'Add a row for each site to the table "Sources by topic" in %s, and name it in your return:\n%s\n' "$SEARCH" "$sites"
      else
        echo "No site to add."
      fi ;;
    3.1) echo "Read each candidate. Write its dependencies and license to the evidence file." ;;
    3.2) echo "Test each candidate against each requirement. Name every id of step 1.3 in the evidence file." ;;
    3.3) cat <<EOF
Run the comparator and grader of anthropic-skill-creator. Write the result to the evidence file.
They cost model calls. To skip, ask the user, start the file with "SKIPPED: reason" and add --approved.
EOF
      ;;
    3.4) cat <<EOF
Evidence file lines:
  LANGUAGE: <language, or none>
  OWNER: <path of the SKILL.md or agent file that owns the result>
  NAME: <name of the script or component to build>
EOF
      ;;
    3.5) cat <<EOF
Write 2 or 3 test prompts. Run them without the new skill or change.
Evidence file: one "PROMPT: ..." line each, what happened, then "RESULT: fail" or "RESULT: pass".
On pass, do not build. Tell the user. Add --approved only if the user wants it built anyway.
EOF
      ;;
    4.1) echo "The script runs preflight.sh --require shellcheck when you run done." ;;
    4.2) echo "Write the interface to the evidence file: --help, exit codes, --dry-run (or why it has none)."
      echo "Add a line FIXED: with the records that are never rewritten once made (or none, with why)." ;;
    4.3) cat <<EOF
Load aide-manager-skill-build, then its level for your kind: -build-skill, -build-agent or -build-template.
  sh $BUILD/scaffold.sh skill|agent NAME "DESCRIPTION"
Keep the license notices of copied work. List each built file, one path per line, in the evidence file.
EOF
      ;;
    4.4) echo "Name the result (NAME of step 3.4) in the OWNER file of step 3.4. The script checks it." ;;
    5.1) cat <<EOF
Test each requirement and bad options. Name every id of step 1.3 with its result in the evidence file.
Run the whole user journey twice, end to end. Check that each FIXED record of step 4.2 is byte for byte the same.
Add a line ROUNDTRIP: with the checksums before and after, or none, with why.
The script runs sh -n and shellcheck on each built .sh file when you run done.
EOF
      ;;
    5.2) echo "Run the component in a new scratch folder. Save the output to the evidence file." ;;
    5.3) cat <<EOF
Run the evals, improve, test again. Write the results to the evidence file.
The eval loop needs the user's yes. To skip, start the file with "SKIPPED: reason" and add --approved.
EOF
      ;;
    5.4) echo "The script runs lint-all.sh when you run done. Fix each FAIL first." ;;
    5.5) flag=' --approved'; cat <<EOF
Write the commit message to the evidence file. Show it to the user and wait for a yes.
  sh $CORE/commit.sh commit --repo $aide_source -m "\$(cat $DIR/commit-message.txt)" --approved
Run done after the commit succeeds. For a report to the user, use aide-core-skill-scribe.
EOF
      ;;
  esac
  [ -z "$ev" ] || printf 'Evidence: %s/%s\n' "$DIR" "$ev"
  printf 'Then: sh %s/workflow.sh done %s %s%s\n' "$HERE" "$TOPIC" "$s" "$flag"
}

need_line() { grep -q -- "$1" "$EV" || refuse "$EV needs a line that matches: $2"; }

ids_in() { grep -ow 'R[0-9][0-9]*' "$1" | sort -u; }

need_ids() {
  ids_in "$(recorded 1.3)" | while IFS= read -r id; do
    grep -qw -- "$id" "$EV" || refuse "$EV does not name requirement $id"
  done
}

field() { sed -n "s/^$1:[[:space:]]*//p" "$2" | head -n 1; }

abs_path() {
  case $1 in
    /*) printf '%s\n' "$1" ;;
    *) printf '%s/%s\n' "$WS" "$1" ;;
  esac
}

# Skipping a costly step needs the user's yes.
skip_needs_yes() {
  if head -n 1 "$EV" | grep -q '^SKIPPED:' && [ "$APPROVED" != yes ]; then
    refuse "a skip needs the user's yes (--approved)"
  fi
}

check_step() {
  case $1 in
    1.2) [ "$APPROVED" = yes ] || refuse "step 1.2 needs the user's approval (--approved)" ;;
    1.3) [ -n "$(ids_in "$EV")" ] || refuse "$EV names no requirement id"
      ids_in "$EV" | while IFS= read -r id; do
        sh "$REQ" show "$id" >/dev/null 2>&1 || refuse "requirement $id does not exist"
      done ;;
    1.4) sh "$REQ" check || refuse "requirements.sh check failed" ;;
    2.2) if head -n 1 "$EV" | grep -q '^SKIPPED:'; then skip_needs_yes
      elif head -n 1 "$EV" | grep -q '^<!-- kind: '; then
        name=${EV##*/}
        sh "$CORE/../../aide-core-skill-scribe/scripts/scribe.sh" lint "${name%.md}" ||
          refuse "the research report does not pass scribe.sh lint"
      else sh "$CORE/report.sh" lint "$EV" --template research --dir "$(dirname -- "$EV")" ||
        refuse "the research report does not pass report.sh lint"
      fi ;;
    2.3) sites=$(new_sites)
      [ -z "$sites" ] || refuse "not in the sources table: $(printf '%s' "$sites" | tr '\n' ' ')" ;;
    3.2) need_ids ;;
    5.1) need_ids; need_line '^ROUNDTRIP:' 'ROUNDTRIP: result' ;;
    3.3 | 5.3) skip_needs_yes ;;
    3.4) need_line '^LANGUAGE:' 'LANGUAGE: x'; need_line '^OWNER:' 'OWNER: path'
      need_line '^NAME:' 'NAME: x' ;;
    3.5) need_line '^PROMPT:' 'PROMPT: text'
      need_line '^RESULT: \(fail\|pass\)$' 'RESULT: fail or RESULT: pass'
      if grep -q '^RESULT: pass$' "$EV" && ! grep -q '^RESULT: fail$' "$EV" && [ "$APPROVED" != yes ]; then
        refuse "the baseline passed, so do not build. Tell the user; --approved only if they want it anyway"
      fi ;;
    4.1) sh "$CORE/preflight.sh" --require shellcheck >/dev/null || refuse "preflight failed" ;;
    4.2) need_line '--help' '--help'; need_line '[Ee]xit' 'exit codes'; need_line '--dry-run' '--dry-run'; need_line '^FIXED:' 'FIXED: records' ;;
    4.3) while IFS= read -r f; do
        [ -n "$f" ] || continue
        p=$(abs_path "$f")
        [ -f "$p" ] || refuse "built file is missing: $f"
        if grep -q 'TODO-AIDE:' "$p"; then refuse "TODO-AIDE marker left in $f"; fi
      done < "$EV" ;;
    4.4) own=$(recorded 3.4)
      o=$(abs_path "$(field OWNER "$own")"); n=$(field NAME "$own")
      [ -f "$o" ] || refuse "owner file is missing: $o"
      grep -qF -- "$n" "$o" || refuse "$o does not name $n" ;;
    5.1-scripts) while IFS= read -r f; do
        case $f in *.sh) ;; *) continue ;; esac
        p=$(abs_path "$f")
        sh -n "$p" || refuse "sh -n failed: $f"
        case $(head -n 1 "$p") in *bash*) sh_=bash ;; *) sh_='sh' ;; esac; shellcheck -s "$sh_" "$p" || refuse "shellcheck failed: $f"
      done < "$(recorded 4.3)" ;;
    5.4) sh "$LINT" --root "${AIDE_LINT_ROOT:-$WS}" || refuse "lint-all.sh has a FAIL" ;;
    5.5) [ "$APPROVED" = yes ] || refuse "step 5.5 needs the user's approval of the commit message (--approved)" ;;
  esac
}

load_topic() {
  case $TOPIC in '' | -* | *[!a-z0-9-]*) usage_error "bad topic: '$TOPIC'" ;; esac
  DIR=$ROOT/$TOPIC.d
  case $TOPIC in
    [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]-*)
      if d=$(AIDE_DELIVERABLES_DIR=$ROOT sh "$LIB" path "$TOPIC" 2>/dev/null); then DIR=$d; fi ;;
  esac
  STATE=$DIR/workflow.tsv
}

need_state() { [ -f "$STATE" ] || refuse "no workflow for '$TOPIC'. Run: workflow.sh new $TOPIC"; }

finish() {
  step=$1
  cur=$(current)
  case " $STEPS " in *" $step "*) ;; *) usage_error "unknown step: $step" ;; esac
  [ "$step" = "$cur" ] || refuse "current step is $cur, not $step"
  EV=$GIVEN
  [ -n "$EV" ] || EV=$(default_evidence "$step")
  if [ -n "$EV" ]; then
    case $EV in
      /*) ;;
      *) if [ -e "$DIR/$EV" ] || [ ! -e "$EV" ]; then EV=$DIR/$EV; else EV=$PWD/$EV; fi ;;
    esac
    { [ -f "$EV" ] && [ -s "$EV" ]; } || refuse "evidence is missing or empty: $EV"
  fi
  check_step "$step"
  [ "$step" != 5.1 ] || check_step 5.1-scripts
  printf '%s\t%s\t%s\t%s\n' "$step" "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$APPROVED" "$EV" >> "$STATE"
  printf 'done %s. Current: %s\n' "$step" "$(current)"
}

show_status() {
  if [ -z "$TOPIC" ]; then
    for STATE in "$ROOT"/*.d/workflow.tsv "$ROOT"/*/[0-9][0-9][0-9][0-9]-*.d/workflow.tsv; do
      [ -f "$STATE" ] || continue
      t=${STATE%.d/workflow.tsv}
      printf '%s: %s\n' "${t##*/}" "$(current)"
    done
    return 0
  fi
  load_topic
  need_state
  for s in $STEPS; do
    awk -F '\t' -v s="$s" -v t="$(title "$s")" '$1 == s { f = 1; a = ($3 == "yes") ? " (approved)" : "" }
      END { printf "%s %s %s%s\n", (f ? "[x]" : "[ ]"), s, t, a }' "$STATE"
  done
}

main() {
  cmd=''; TOPIC=''; step=''; GIVEN=''; APPROVED=no; VERB=create
  while [ $# -gt 0 ]; do
    case $1 in
      -h | --help) usage; return 0 ;;
      --approved) APPROVED=yes ;;
      --verb) [ $# -ge 2 ] || usage_error "missing value for --verb"; VERB=$2; shift ;;
      --evidence) [ $# -ge 2 ] || usage_error "missing value for --evidence"; GIVEN=$2; shift ;;
      --evidence=*) GIVEN=${1#*=} ;;
      -*) usage_error "unknown option: $1" ;;
      *)
        if [ -z "$cmd" ]; then cmd=$1
        elif [ -z "$TOPIC" ]; then TOPIC=$1
        elif [ -z "$step" ]; then step=$1
        else usage_error "unexpected argument: $1"
        fi ;;
    esac
    shift
  done
  case $cmd in
    new | next) { [ -n "$TOPIC" ] && [ -z "$step" ]; } || usage_error "$cmd needs one TOPIC" ;;
    done) [ -n "$step" ] || usage_error "done needs TOPIC and STEP" ;;
    status) [ -z "$step" ] || usage_error "status takes one TOPIC at most"; show_status; return 0 ;;
    *) usage_error "command must be new, next, done or status" ;;
  esac
  load_topic
  case $cmd in
    new)
      [ ! -f "$STATE" ] || refuse "workflow exists: $STATE"
      # A new topic becomes a librarian task; an existing TOPIC.d or task folder is kept.
      if [ ! -d "$DIR" ]; then
        for STATE in "$ROOT"/aide-manager/[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]-"$VERB-$TOPIC".d/workflow.tsv; do
          [ ! -f "$STATE" ] || [ "$(current)" = end ] || refuse "open workflow exists: $STATE"
        done
        DIR=$(AIDE_DELIVERABLES_DIR=$ROOT sh "$LIB" new aide-manager "$VERB" "$TOPIC") || refuse "librarian new failed"
        TOPIC=${DIR##*/}
        TOPIC=${TOPIC%.d}
        STATE=$DIR/workflow.tsv
      fi
      : > "$STATE"
      printf 'created %s\nnext: sh %s/workflow.sh next %s\n' "$DIR" "$HERE" "$TOPIC" ;;
    next)
      need_state
      cur=$(current)
      if [ "$cur" = end ]; then echo "Topic $TOPIC: all steps are done."; else show_step "$cur"; fi ;;
    done) need_state; finish "$step" ;;
  esac
}

main "$@"
