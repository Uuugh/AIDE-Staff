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
STAFF=$SKILLS/aide-assistant-skill-todo/scripts/staffdb.py
TODO=$SKILLS/aide-assistant-skill-todo/scripts/todo.sh
STEPS='1.1 1.2 1.3 1.4 2.1 2.2 2.3 3.1 3.2 3.3 3.4 3.5 4.1 4.2 4.3 4.4 5.1 5.2 5.3 5.4 5.5'
TAB=$(printf '\t')

usage() {
  cat <<EOF
Usage:
  workflow.sh new TOPIC [--verb VERB]   a new TOPIC becomes a librarian task; use the printed id
  workflow.sh next TOPIC      print only the current step and its commands
  workflow.sh done TOPIC STEP [--evidence PATH] [--approved]
  workflow.sh status [TOPIC]
  workflow.sh files TOPIC [--dry-run]   write the changed files of the repo to the evidence file of step 4.3
  workflow.sh run TOPIC [--dry-run] -- CMD...  run CMD in a new scratch folder; save the output to run.log of step 5.2
  workflow.sh summary TOPIC   print the return: files, requirement ids, lint result, skips (12 lines or fewer)
new: TOPIC may start with a verb (change-foo); a task folder that the librarian made for it is kept.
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

# rows: the done steps of TOPIC from the staff store: step, time, approved (yes/no), evidence.
rows() {
  out=$(python3 -I "$STAFF" wf-rows "$TOPIC") || { echo "workflow.sh: cannot read the staff store" >&2; exit 1; }
  [ -z "$out" ] || printf '%s\n' "$out"
}

# wf_has TOPIC: 0 when the store holds a workflow for TOPIC.
wf_has() { python3 -I "$STAFF" wf-has "$1"; }

current() {
  done_steps=$(rows)
  for s in $STEPS; do
    if ! printf '%s\n' "$done_steps" | awk -F '\t' -v s="$s" '$1 == s { f = 1 } END { exit !f }'; then
      printf '%s\n' "$s"
      return 0
    fi
  done
  echo end
}

# Evidence path that a finished step recorded.
recorded() { rows | awk -F '\t' -v s="$1" '$1 == s { print $4; exit }'; }

# after_write: rebuild the todo page after a change to a workflow, as todo.sh does for its own.
after_write() {
  [ -z "${AIDE_TODO_NO_PAGE:-}" ] || return 0
  sh "$TODO" page >/dev/null || printf 'workflow.sh: page not updated; run todo.sh page to retry\n' >&2
}

# Host names with 3 or more cited ledger sources that the sources table lacks.
new_sites() {
  rep=$(recorded 2.2)
  led=$(dirname -- "$rep")/ledger.tsv
  [ -f "$led" ] || return 0   # a skipped search has no ledger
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

# Text of a step that needs the user's yes.
yes_route() {
  cat <<EOF
Ask the user with the question tool. If the caller told you not to ask, or you cannot, run
  todo.sh report TASK STEP --note "needs the user's yes: WHAT"
and wait for the assistant's ok. Pass --approved only after that yes.
EOF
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
Ask the user yourself. If the caller says no interview, decide from the task and the requirements,
and write each assumption to the evidence file (marked ASSUMPTION:).
Write the questions and answers to the evidence file.
EOF
      ;;
    1.2) flag=' --approved'; cat <<EOF
Write the requirements and the names (the user's words) briefly to the evidence file.
Show it to the user and wait for a yes. Never assume the yes.
$(yes_route)
EOF
      ;;
    1.3) cat <<EOF
1. Read the rules: sh $REQ list --for skill      (or --for agent)
2. Add a rule only when the list has none like it:
   sh $REQ add --text T --reason R --applies-to A     (it prints the new id)
3. Write each id that applies to this topic, old and new, to the evidence file (R1 R2 ...).
EOF
      ;;
    1.4) echo "The script runs requirements.sh check when you run done." ;;
    2.1) sh "$CORE/components.sh" --root "$WS" > "$DIR/components.md"
      cat <<EOF
Read $DIR/components.md. Also search other scripts, skills and earlier reports in $ROOT.
Write what exists and what you can reuse to the evidence file.
EOF
      ;;
    2.2) cat <<EOF
To skip, the user must say yes: start the evidence file with 'SKIPPED: reason' and add --approved.
$(yes_route)
Load aide-researcher-skill (sources table: aide-core-websearch). Use this run folder:
  RUN=$DIR/research
Finish its report.md. The script lints it (problems=0) when you run done.
A report made with scribe.sh is the file $DIR/$TOPIC.md: pass it with --evidence.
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
They cost model calls. To skip, start the file with "SKIPPED: reason" and add --approved.
$(yes_route)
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
$(yes_route)
EOF
      ;;
    4.1) echo "The script runs preflight.sh --require shellcheck when you run done." ;;
    4.2) echo "Write the interface to the evidence file: --help, exit codes, --dry-run (or why it has none)."
      echo "Add a line FIXED: with the records that are never rewritten once made (or none, with why)." ;;
    4.3) cat <<EOF
Load aide-manager-skill-build, then its level for your kind: -build-skill, -build-agent or -build-template.
  sh $BUILD/scaffold.sh skill|agent NAME "DESCRIPTION"
Keep the license notices of copied work.
List each built file, one path per line, in the evidence file. The script can do it:
  sh $HERE/workflow.sh files $TOPIC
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
    5.2) cat <<EOF
Run the component in a new scratch folder. The script saves the output and the exit code:
  sh $HERE/workflow.sh run $TOPIC -- COMMAND...
The evidence file must end with the line "exit: 0".
EOF
      ;;
    5.3) cat <<EOF
Run the evals, improve, test again. Write the results to the evidence file.
The eval loop needs the user's yes (R67). To skip, start the file with "SKIPPED: reason" and add --approved.
$(yes_route)
EOF
      ;;
    5.4) echo "The script runs lint-all.sh when you run done. Fix each FAIL first." ;;
    5.5) flag=' --approved'; cat <<EOF
Write the commit message to the evidence file. The manager never runs commit.sh --approved or
todo.sh ok: the assistant shows the message to the user and commits. A caller that commits itself runs:
  sh $CORE/commit.sh commit --repo $aide_source -m "\$(cat $DIR/commit-message.txt)" --approved
Run done when the assistant says the commit is made. For the return, run:
  sh $HERE/workflow.sh summary $TOPIC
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

mark=AIDE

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
        [ "$EV" = "$DIR/$TOPIC.md" ] || refuse "a scribe report must be $DIR/$TOPIC.md (scribe.sh finds a report by its task)"
        AIDE_DELIVERABLES_DIR=$ROOT sh "$CORE/../../aide-core-skill-scribe/scripts/scribe.sh" lint "$TOPIC" ||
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
        case $f in */templates/*) continue ;; esac   # a template keeps its markers on purpose; the marker is split so that this file does not hold it
        if grep -q "TODO-${mark}:" "$p"; then refuse "marker TODO-$mark left in $f"; fi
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
    5.2) [ "$(tail -n 1 "$EV")" = 'exit: 0' ] || refuse "$EV must end with 'exit: 0' (make it with: workflow.sh run)" ;;
    5.4) out=$(sh "$LINT" --root "${AIDE_LINT_ROOT:-$WS}") || { printf '%s\n' "$out" | tail -n 5; refuse "lint-all.sh has a FAIL"; }
      printf '%s\n' "$out" | tail -n 1 > "$DIR/lint.txt" ;;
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
}

need_state() { wf_has "$TOPIC" || refuse "no workflow for '$TOPIC'. Run: workflow.sh new $TOPIC"; }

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
  python3 -I "$STAFF" wf-add "$TOPIC" "$step" "$( [ "$APPROVED" = yes ] && echo yes || echo no )" "$EV" >/dev/null
  printf 'done %s. Current: %s\n' "$step" "$(current)"
}

show_status() {
  if [ -z "$TOPIC" ]; then
    for t in $(python3 -I "$STAFF" wf-topics); do
      TOPIC=$t
      printf '%s: %s\n' "$t" "$(current)"
    done
    return 0
  fi
  load_topic
  need_state
  done_steps=$(rows)
  for s in $STEPS; do
    printf '%s\n' "$done_steps" | awk -F '\t' -v s="$s" -v t="$(title "$s")" '$1 == s { f = 1; a = ($3 == "yes") ? " (approved)" : "" }
      END { printf "%s %s %s%s\n", (f ? "[x]" : "[ ]"), s, t, a }'
  done
}

# files: the changed and new files of the repo, one path per line (evidence of step 4.3).
cmd_files() {
  list=$(git -C "${AIDE_FILES_REPO:-$WS}" status --porcelain --untracked-files=all 2>/dev/null |
    awk '{ if ($1 ~ /^D/ || $2 ~ /^D/) next; p = substr($0, 4); sub(/.* -> /, "", p); print p }') ||
    refuse "git status failed in $WS"
  [ -n "$list" ] || refuse "no changed file in $WS"
  if [ "$DRY" = yes ]; then printf '%s\n' "$list"; return 0; fi
  printf '%s\n' "$list" > "$DIR/build.txt"
  printf 'wrote %s (%s files)\n' "$DIR/build.txt" "$(printf '%s\n' "$list" | wc -l | tr -d ' ')"
}

# run: CMD in a new scratch folder; command, output and exit code go to run.log (evidence of step 5.2).
cmd_run() {
  [ $# -gt 0 ] || usage_error "run needs a command after --"
  if [ "$DRY" = yes ]; then printf 'would run in a new scratch folder: %s\n' "$*"; return 0; fi
  scratch=$(mktemp -d "${TMPDIR:-/tmp}/workflow-run.XXXXXX") || refuse "mktemp failed"
  printf '$ %s\n' "$*" > "$DIR/run.log"
  rc=0
  (cd "$scratch" && "$@") >> "$DIR/run.log" 2>&1 || rc=$?
  rm -rf -- "$scratch"
  printf 'exit: %s\n' "$rc" >> "$DIR/run.log"
  tail -n 5 "$DIR/run.log"
  [ "$rc" = 0 ] || refuse "the command failed; see $DIR/run.log"
}

# summary: the return of a build in 12 lines or fewer.
cmd_summary() {
  n=0; done_steps=$(rows)
  for s in $STEPS; do
    printf '%s\n' "$done_steps" | awk -F '\t' -v s="$s" '$1 == s { f = 1 } END { exit !f }' && n=$((n + 1))
  done
  printf 'Topic %s: %s of %s steps done, current %s\n' "$TOPIC" "$n" "$(echo "$STEPS" | awk "{ print NF }")" "$(current)"
  if [ -s "$DIR/build.txt" ]; then
    total=$(wc -l < "$DIR/build.txt" | tr -d ' ')
    printf 'Files (%s):\n' "$total"; head -n 5 "$DIR/build.txt" | sed 's/^/  /'
    [ "$total" -le 5 ] || printf '  and %s more: %s\n' "$((total - 5))" "$DIR/build.txt"
  fi
  [ ! -s "$DIR/ids.txt" ] || printf 'Requirements: %s\n' "$(ids_in "$DIR/ids.txt" | tr '\n' ' ')"
  [ ! -s "$DIR/lint.txt" ] || printf 'Lint: %s\n' "$(cat "$DIR/lint.txt")"
  for f in "$DIR"/*.md; do
    [ -f "$f" ] && head -n 1 "$f" | grep -q '^SKIPPED:' && printf 'Skipped: %s\n' "${f##*/}"
  done
  return 0
}

main() {
  cmd=''; TOPIC=''; step=''; GIVEN=''; APPROVED=no; VERB=create; DRY=no
  while [ $# -gt 0 ]; do
    case $1 in
      -h | --help) usage; return 0 ;;
      --approved) APPROVED=yes ;;
      --dry-run) DRY=yes ;;
      --) shift; break ;;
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
    files | summary) { [ -n "$TOPIC" ] && [ -z "$step" ]; } || usage_error "$cmd needs one TOPIC" ;;
    run) [ -n "$TOPIC" ] || usage_error "run needs TOPIC and -- COMMAND" ;;
    status) [ -z "$step" ] || usage_error "status takes one TOPIC at most"; show_status; return 0 ;;
    *) usage_error "command must be new, next, done or status" ;;
  esac
  if [ "$cmd" = new ]; then
    # A topic that already holds the verb: change-foo is verb change, topic foo.
    for v in create change fix compare research review help; do
      case $TOPIC in "$v"-*) VERB=$v; TOPIC=${TOPIC#"$v"-}; break ;; esac
    done
  fi
  load_topic
  case $cmd in
    files) need_state; cmd_files ;;
    run) need_state; cmd_run "$@" ;;
    summary) need_state; cmd_summary ;;
    new)
      if wf_has "$TOPIC"; then refuse "workflow exists: $TOPIC"; fi
      # A new topic becomes a librarian task. A task folder of the librarian for it, an existing
      # TOPIC.d or a full task id is kept: never make a second folder.
      if [ ! -d "$DIR" ]; then
        case $TOPIC in [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]-*)
          refuse "no task folder for '$TOPIC'. Give the subject only, for example: workflow.sh new my-topic" ;; esac
        found=''
        for d in "$ROOT"/aide-manager/[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]-"$VERB-$TOPIC".d; do
          [ -d "$d" ] || continue
          name=${d##*/}; name=${name%.d}
          if wf_has "$name"; then
            TOPIC=$name
            [ "$(current)" = end ] || refuse "open workflow exists: $d"
          else
            found=$d
          fi
        done
        if [ -n "$found" ]; then DIR=$found
        else DIR=$(AIDE_DELIVERABLES_DIR=$ROOT sh "$LIB" new aide-manager "$VERB" "$TOPIC") || refuse "librarian new failed"
        fi
        TOPIC=${DIR##*/}
        TOPIC=${TOPIC%.d}
      fi
      python3 -I "$STAFF" wf-new "$TOPIC" >/dev/null
      printf 'created %s\nnext: sh %s/workflow.sh next %s\n' "$DIR" "$HERE" "$TOPIC"
      after_write ;;
    next)
      need_state
      cur=$(current)
      if [ "$cur" = end ]; then echo "Topic $TOPIC: all steps are done."; else show_step "$cur"; fi ;;
    done) need_state; finish "$step"; after_write ;;
  esac
}

main "$@"
