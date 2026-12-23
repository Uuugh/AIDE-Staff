#!/bin/sh
# shellcheck disable=SC2154 # the aide_ variables come from paths.sh
# handoff.sh - read and update the assistant's working-memory handoff file.
# Shell: POSIX sh. Needs: awk, mktemp, wc, tr, date, mv, cat, dirname, ls, sed, head.
set -eu
# shellcheck source=/dev/null
. "$(dirname -- "$0")/../../aide-core/scripts/paths.sh"

HANDOFF_DIR=$aide_agents
WORK=''

usage() {
  cat <<'EOF'
Usage:
  handoff.sh [--agent NAME] init
  handoff.sh [--agent NAME] [--session ID] show
  handoff.sh [--agent NAME] list
  handoff.sh [--agent NAME] add SECTION TEXT...
  handoff.sh [--agent NAME] set SECTION TEXT...
  handoff.sh [--agent NAME] check [--max N]
The file is NAME-handoff.md in the handoff folder of paths.sh (show prints it).
With a session id the file is NAME-handoff--ID.md, so two sessions of one agent
do not overwrite each other. The id is --session ID, else $OPENCODE_SESSION_ID
(letters, digits, _ and -). With no id the single NAME-handoff.md is used.
NAME is aide- plus letters, digits and hyphens. The default NAME is aide-assistant.
--file FILE overrides the path (for tests). AIDE_AGENTS_DIR overrides the folder.
Sections: Goal, "Verified facts", Done, Decisions, "Open questions", Next, Unverified.
init   creates the file with empty sections. It never overwrites.
show   prints the file. Without a session file it prints the newest handoff of
       the agent (by modified time) and says which file on stderr.
list   lists the handoff files of the agent with Saved and Session.
add    appends one bullet to a section. An identical bullet is not added twice.
set    replaces a section with one bullet (use it for Goal and Next).
       add and set refuse Decisions (exit 2). Use (skill aide-assistant-skill-decisions): decisions.sh add --title T --decision D --why W
check  exits 1 when the file has more than N lines (default 120).
       Keep the file short: the next session reads all of it.
Exit: 0 ok, 1 problem or runtime failure, 2 usage error.
EOF
}

usage_error() { printf 'handoff.sh: %s\n' "$*" >&2; usage >&2; exit 2; }
die() { printf 'handoff.sh: %s\n' "$*" >&2; exit 1; }
newest_file() { # newest NAME-handoff*.md of the agent, empty when none
  # shellcheck disable=SC2012 # names are built from validated parts
  ls -t -- "$HANDOFF_DIR/$agent-handoff.md" "$HANDOFF_DIR/$agent-handoff--"*.md 2>/dev/null | head -n 1
}

cleanup() { [ -z "$WORK" ] || rm -rf -- "$WORK"; }

valid_section() {
  case $1 in
    Goal|"Verified facts"|Done|Decisions|"Open questions"|Next|Unverified) return 0 ;;
    *) return 1 ;;
  esac
}

install_file() { # src dest
  aide_need_writable "$(dirname -- "$2")"
  cat -- "$1" > "$2.new" && mv -- "$2.new" "$2"
}

take() {
  if [ -z "$cmd" ]; then
    cmd=$1
  elif { [ "$cmd" = add ] || [ "$cmd" = set ]; } && [ -z "$section" ]; then
    section=$1
  elif [ "$cmd" = add ] || [ "$cmd" = set ]; then
    text="${text:+$text }$1"
  else
    usage_error "unexpected argument: $1"
  fi
}

edit_section() { # mode: add|set
  mode=$1
  valid_section "$section" || usage_error "unknown section: $section"
  if [ "$section" = Decisions ]; then
    printf 'handoff.sh: %s Decisions is refused. Decisions live in the decisions log. Use (skill aide-assistant-skill-decisions): decisions.sh add --title T --decision D --why W\n' "$mode" >&2
    exit 2
  fi
  [ -n "$text" ] || usage_error "$mode needs TEXT"
  [ -f "$file" ] || die "file not found: $file (run init first)"
  clean=$(printf '%s' "$text" | tr '\r\n' '  ')
  if ! S=$section T=$clean M=$mode awk '
    function dump(   i, dup) {
      dup = 0
      if (ENVIRON["M"] == "add") {
        for (i = 1; i <= nb; i++) { print body[i]; if (body[i] == "- " ENVIRON["T"]) dup = 1 }
        if (!dup) print "- " ENVIRON["T"]
      } else {
        print "- " ENVIRON["T"]
      }
    }
    BEGIN { h = "## " ENVIRON["S"] }
    {
      if (insec) {
        if ($0 ~ /^## /) { dump(); print ""; insec = 0; print; next }
        if ($0 ~ /^[ \t]*$/ || $0 == "(none)") next
        body[++nb] = $0
        next
      }
      print
      if ($0 == h) { insec = 1; found = 1; print "" }
    }
    END { if (insec) dump(); if (!found) exit 3 }
  ' "$file" > "$WORK/a"; then
    die "section header not found in $file: ## $section"
  fi
  NOW=$(date '+%F %H:%M') awk '{ sub(/^Saved: [0-9-]+ [0-9:]+/, "Saved: " ENVIRON["NOW"]); print }' \
    "$WORK/a" > "$WORK/b"
  install_file "$WORK/b" "$file" || die "cannot write $file"
  printf 'ok: %s %s\n' "$mode" "$section"
}

main() {
  file=""
  agent=aide-assistant
  session=${OPENCODE_SESSION_ID:-}
  max=120
  cmd=''
  section=''
  text=''
  while [ $# -gt 0 ]; do
    case $1 in
      -h|--help) usage; return 0 ;;
      --file)
        [ $# -ge 2 ] || usage_error "missing value for --file"
        file=$2; shift 2 ;;
      --file=*) file=${1#*=}; shift ;;
      --agent)
        [ $# -ge 2 ] || usage_error "missing value for --agent"
        agent=$2; shift 2 ;;
      --agent=*) agent=${1#*=}; shift ;;
      --session)
        [ $# -ge 2 ] || usage_error "missing value for --session"
        session=$2; shift 2 ;;
      --session=*) session=${1#*=}; shift ;;
      --max)
        [ $# -ge 2 ] || usage_error "missing value for --max"
        max=$2; shift 2 ;;
      --max=*) max=${1#*=}; shift ;;
      --) shift; break ;;
      -*) usage_error "unknown option: $1" ;;
      *) take "$1"; shift ;;
    esac
  done
  while [ $# -gt 0 ]; do take "$1"; shift; done
  [ -n "$cmd" ] || usage_error "a command is required (init|show|list|add|set|check)"
  case $agent in aide-*) ;; *) usage_error "--agent must start with aide-" ;; esac
  case ${agent#aide-} in ''|*[!a-z0-9-]*) usage_error "--agent has bad characters" ;; esac
  case $session in *[!A-Za-z0-9_-]*) usage_error "--session has bad characters" ;; esac
  explicit=$file
  if [ -z "$file" ]; then
    if [ -n "$session" ]; then file="$HANDOFF_DIR/$agent-handoff--$session.md"
    else file="$HANDOFF_DIR/$agent-handoff.md"; fi
  fi
  case $max in ''|*[!0-9]*) usage_error "--max must be a non-negative integer" ;; esac

  WORK=$(mktemp -d) || die "cannot create a temp folder"
  trap cleanup EXIT

  case $cmd in
    init)
      if [ -e "$file" ]; then
        printf 'exists: %s\n' "$file"
        return 0
      fi
      aide_need_writable "$(dirname -- "$file")"
      mkdir -p -- "$(dirname -- "$file")" || die "cannot create the folder for $file"
      {
        printf '# Handoff: aide-assistant\n\nSaved: %s. Read this first. Then load the skill "aide-assistant".\n' \
          "$(date '+%F %H:%M')"
        [ -z "$session" ] || printf 'Session: %s\n' "$session"
        for s in "Goal" "Verified facts" "Done" "Decisions" "Open questions" "Next" "Unverified"; do
          printf '\n## %s\n\n(none)\n' "$s"
        done
      } > "$WORK/new"
      install_file "$WORK/new" "$file" || die "cannot write $file"
      printf 'created: %s\n' "$file"
      ;;
    show)
      # A pending merge pointer from the installer comes first, so the first agent sees it.
      if [ -f "$aide_state/aide-merge-handoff.md" ]; then
        cat -- "$aide_state/aide-merge-handoff.md"
        printf '\n---\n'
      fi
      if [ ! -f "$file" ] && [ -z "$explicit" ]; then
        alt=$(newest_file)
        if [ -n "$alt" ]; then
          printf 'handoff.sh: no handoff for this session; showing newest: %s\n' "$alt" >&2
          file=$alt
        fi
      elif [ -z "$explicit" ] && [ -z "$session" ]; then
        alt=$(newest_file)
        if [ "$alt" != "$file" ]; then
          printf 'handoff.sh: showing newest: %s\n' "$alt" >&2
          file=$alt
        fi
      fi
      [ -f "$file" ] || die "file not found: $file (run init first)"
      cat -- "$file"
      ;;
    list)
      for f in "$HANDOFF_DIR/$agent-handoff.md" "$HANDOFF_DIR/$agent-handoff--"*.md; do
        [ -f "$f" ] || continue
        sv=$(sed -n 's/^Saved: \([0-9-]* [0-9:]*\).*/\1/p' "$f" | head -n 1)
        ss=$(sed -n 's/^Session: //p' "$f" | head -n 1)
        printf '%s\tsaved=%s\tsession=%s\n' "$f" "${sv:-?}" "${ss:--}"
      done
      ;;
    add|set)
      edit_section "$cmd"
      ;;
    check)
      [ -f "$file" ] || die "file not found: $file (run init first)"
      n=$(wc -l < "$file" | tr -d ' ')
      if [ "$n" -gt "$max" ]; then
        printf 'lines=%s max=%s TOO LONG: move old items out of Done and Verified facts\n' "$n" "$max"
        return 1
      fi
      printf 'lines=%s max=%s ok\n' "$n" "$max"
      ;;
    *) usage_error "unknown command: $cmd" ;;
  esac
}

main "$@"
