#!/bin/sh
# ask.sh - build the JSON for the question tool, with the AIDE standard options (AIDE core).
# Shell: POSIX sh. Needs: awk.
set -eu

usage() {
  cat <<'EOF'
Usage: ask.sh [--header TEXT] QUESTION OPTION...
OPTION is "label" or "label|description". At most 3 options (the script adds the 4th).
Prints the "questions" JSON array for the question tool:
  - the first option gets " (Recommended)" at the end of its label;
  - the script adds the last option "Talk about it first". If the user picks it,
    stop the form and continue in plain text.
Pass the output as the "questions" argument of the question tool. Ask one question, then wait.
--header: short label, max 30 characters. Default: first 30 characters of QUESTION.
Exit: 0 ok, 2 usage error.
EOF
}

usage_error() { printf 'ask.sh: %s\n' "$*" >&2; usage >&2; exit 2; }

json() { # escape a string and print it in double quotes
  printf '%s' "$1" | awk '
    BEGIN { printf "\"" }
    { if (NR > 1) printf "\\n"
      gsub(/\\/, "\\\\"); gsub(/"/, "\\\""); gsub(/\t/, "\\t"); printf "%s", $0 }
    END { printf "\"" }'
}

main() {
  header=
  while [ $# -gt 0 ]; do
    case $1 in
      -h|--help) usage; return 0 ;;
      --header)
        [ $# -ge 2 ] || usage_error "missing value for --header"
        header=$2; shift 2 ;;
      --) shift; break ;;
      -*) usage_error "unknown option: $1" ;;
      *) break ;;
    esac
  done
  [ $# -ge 2 ] || usage_error "need a QUESTION and at least 1 OPTION"
  question=$1; shift
  [ $# -le 3 ] || usage_error "at most 3 options (got $#)"
  [ -n "$header" ] || header=$(printf '%s' "$question" | cut -c1-30)
  [ "${#header}" -le 30 ] || usage_error "--header is longer than 30 characters"

  printf '[{"question": %s, "header": %s, "options": [' "$(json "$question")" "$(json "$header")"
  first=1
  for o in "$@"; do
    label=${o%%|*}
    desc=
    case $o in *'|'*) desc=${o#*|} ;; esac
    [ -n "$label" ] || usage_error "empty option label"
    [ -n "$desc" ] || desc=$label
    if [ "$first" -eq 1 ]; then
      label="$label (Recommended)"
      first=0
    else
      printf ', '
    fi
    printf '{"label": %s, "description": %s}' "$(json "$label")" "$(json "$desc")"
  done
  printf ', {"label": "Talk about it first", "description": "Skip the form. We continue in plain text."}]}]\n'
}

main "$@"
