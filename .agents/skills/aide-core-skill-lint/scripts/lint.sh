#!/bin/sh
# shellcheck disable=SC2154 # the aide_ variables come from paths.sh
# lint.sh - one lint frame: the rules come from requirements.sh, the checks from checks/KIND/.
# Shell: POSIX sh. Needs: awk, find, sed, sort, tr, mktemp. Optional: the ready tools in the check column.
set -eu
# shellcheck source=/dev/null
. "$(dirname -- "$0")/../../aide-core/scripts/paths.sh"

HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
REQ=${AIDE_REQUIREMENTS_SH:-$HERE/../../aide-requirements/scripts/requirements.sh}
TAB=$(printf '\t')

usage() {
  cat <<'USAGE'
Usage: lint.sh [--root DIR] [--checks DIR] [--verbose] [--dry-run] [--drift] [FILE...]
Lints AIDE files. Default: each file or skill folder under DIR that a kind other than default matches.
A file gets the checks of the default folder and of each kind that matches it.
A folder FILE means the folder and each file in it that a kind matches.
A FILE for which no check runs gives "NOCHECK path" and exit 1, never a silent pass.
Output: "FAIL ID path: message", "PASS ID path" with --verbose, one REVIEW line with the
applicable rules that have no check, then "checked=N pass=N fail=N review=N".
  --root DIR    workspace (default: the office root)
  --checks DIR  check folder (default ../checks)
  --dry-run     print each file, its kinds, targets and checks; run nothing
  --drift       compare the check column with the "# rules:" line of each check script
Kind: checks/KIND/kind.conf with "match GLOB", "skip GLOB" (paths from DIR), "target NAME",
"find GLOB": match a file name in any case, and search all of DIR for it (not repo, node_modules).
Check column: comma list of KIND/NAME: checks/KIND/NAME.sh, else the ready tool NAME.
Check script: NAME.sh FILE ROOT; exit 0 pass, 1 fail (message on stdout), 3 not applicable.
The linter never changes a file.
Exit: 0 no fail, 1 fail, NOCHECK, drift or runtime problem, 2 usage error.
USAGE
}

usage_error() { printf 'lint.sh: %s\n' "$*" >&2; usage >&2; exit 2; }
die() { printf 'lint.sh: %s\n' "$*" >&2; exit 1; }

# kind_matches KIND REL
kind_matches() {
  hit=1
  while read -r word pat; do
    case $word in
      match) # shellcheck disable=SC2254
        case $2 in $pat) hit=0 ;; esac ;;
      skip) # shellcheck disable=SC2254
        case $2 in $pat) return 1 ;; esac ;;
      find) # shellcheck disable=SC2254
        case $(printf '%s' "${2##*/}" | tr '[:upper:]' '[:lower:]') in $pat) hit=0 ;; esac ;;
    esac
  done < "$checks/$1/kind.conf"
  return "$hit"
}

# Set kinds (space list, default first) and targets (comma list) for one path.
classify() {
  kinds=default
  for conf in "$checks"/*/kind.conf; do
    k=${conf%/kind.conf}; k=${k##*/}
    [ "$k" = default ] && continue
    if kind_matches "$k" "$1"; then kinds="$kinds $k"; fi
  done
  base=${1%/}; base=${base##*/}
  targets=$base
  case $1 in
    .agents/skills/*/*) s=${1#.agents/skills/}; targets="$targets,${s%%/*}" ;;
  esac
  for k in $kinds; do
    [ -f "$checks/$k/kind.conf" ] || continue
    while read -r word name; do
      [ "$word" = target ] && targets="$targets,$name"
    done < "$checks/$k/kind.conf"
  done
}

discover() {
  (
    cd "$root"
    for top in AGENTS.md .agents .opencode/agents .claude/agents .codex/agents .github/agents; do
      [ -e "$top" ] || continue
      find "$top" -name node_modules -prune -o -type f -print
      find "$top" -name node_modules -prune -o -type d -print | sed 's#$#/#'
    done
    cat "$checks"/*/kind.conf | while read -r word pat; do
      [ "$word" = find ] || continue
      find . \( -path ./repo -o -name node_modules \) -prune -o -type f -iname "$pat" -print | sed 's#^\./##'
    done
  ) | LC_ALL=C sort -u
}

# run_one KIND/NAME FILE: rc 0 pass, 1 fail, 3 not applicable; message in msg
run_one() {
  name=${1#*/}
  rc=0 msg=''
  if [ -f "$checks/$1.sh" ]; then
    msg=$(sh "$checks/$1.sh" "$2" "$root" </dev/null 2>&1) || rc=$?
    case $rc in 0 | 1 | 3) ;; *) msg="check $1 broke (exit $rc)"; rc=1 ;; esac
  elif command -v "$name" >/dev/null 2>&1; then
    if [ ! -f "$2" ]; then rc=3; return 0; fi
    "$name" "$2" </dev/null >/dev/null 2>&1 || { rc=1; msg="$name reports findings"; }
  else
    rc=1; msg="check is missing: $1"
  fi
}

lint_path() {
  rel=$1
  case $rel in /*) path=$rel; rel=${rel#"$root"/} ;; *) path=$root/$rel ;; esac
  [ -e "$path" ] || die "not found: $path"
  classify "$rel"
  if [ "$explicit" = 0 ] && [ "$kinds" = default ]; then return 0; fi
  checked=$((checked + 1))
  sh "$REQ" checks --for "$targets" > "$tmp/rules" || die "requirements.sh failed"
  [ "$dry" = 0 ] || printf '%s: kinds [%s] targets [%s]\n' "$rel" "$kinds" "$targets"
  while IFS="$TAB" read -r id column; do
    if [ -z "$column" ]; then printf '%s\n' "$id" >> "$tmp/review"; continue; fi
    state=3; why=''
    for c in $(printf '%s' "$column" | tr ',' ' '); do
      case " $kinds " in *" ${c%%/*} "*) ;; *) continue ;; esac
      if [ "$dry" = 1 ]; then printf '  %s %s\n' "$id" "$c"; ran=$((ran + 1)); continue; fi
      run_one "$c" "$path"
      case $rc in
        0) if [ -n "$msg" ]; then
             printf '%s\n' "$msg" | sed "s#^#REVIEW $id $rel: #" >> "$tmp/notes"
             [ "$state" = 1 ] || state=4
           else
             case $state in 1 | 4) ;; *) state=0 ;; esac
           fi ;;
        1) state=1; why="${why:+$why; }$msg" ;;
      esac
    done
    [ "$state" = 3 ] || ran=$((ran + 1))
    case $state in
      0) pass=$((pass + 1)); [ "$verbose" = 0 ] || printf 'PASS %s %s\n' "$id" "$rel" ;;
      1) fail=$((fail + 1)); printf 'FAIL %s %s: %s\n' "$id" "$rel" "$why" ;;
    esac
  done < "$tmp/rules"
}

# One FILE argument: a file, or a folder with everything in it.
lint_arg() {
  if [ -d "$1" ]; then
    d=$(CDPATH='' cd -- "$1" && pwd)
    { find "$d" -name node_modules -prune -o -type f -print
      find "$d" -name node_modules -prune -o -type d -print | sed 's#$#/#'
    } | LC_ALL=C sort > "$tmp/files"
    explicit=0
  else
    d=$(CDPATH='' cd -- "$(dirname -- "$1")" && pwd)
    printf '%s/%s\n' "$d" "${1##*/}" > "$tmp/files"
    explicit=1
  fi
  before=$ran
  while IFS= read -r a <&3; do lint_path "$a"; done 3< "$tmp/files"
  if [ "$ran" = "$before" ]; then
    printf 'NOCHECK %s: no check applies to this path\n' "$1"
    nocheck=$((nocheck + 1))
  fi
}

drift() {
  bad=0
  sh "$REQ" checks > "$tmp/rules" || die "requirements.sh failed"
  : > "$tmp/claims"
  while IFS="$TAB" read -r id column; do
    for c in $(printf '%s' "$column" | tr ',' ' '); do
      printf '%s %s\n' "$id" "$c" >> "$tmp/claims"
      if [ -f "$checks/$c.sh" ]; then
        grep -q "^# rules:.* $id\( \|$\)" "$checks/$c.sh" ||
          { printf 'DRIFT %s: the column names %s, but the script does not list it\n' "$id" "$c"; bad=$((bad + 1)); }
      elif ! command -v "${c#*/}" >/dev/null 2>&1; then
        printf 'DRIFT %s: no script and no tool: %s\n' "$id" "$c"; bad=$((bad + 1))
      fi
    done
  done < "$tmp/rules"
  for s in "$checks"/*/*.sh; do
    [ -f "$s" ] || continue
    c=${s#"$checks"/}; c=${c%.sh}
    # shellcheck disable=SC2013
    for id in $(sed -n 's/^# rules://p' "$s"); do
      grep -qxF -- "$id $c" "$tmp/claims" ||
        { printf 'DRIFT %s: %s lists it, but the column does not name the script\n' "$id" "$c"; bad=$((bad + 1)); }
    done
  done
  printf 'drift=%s\n' "$bad"
  [ "$bad" -eq 0 ]
}

main() {
  root=$aide_root
  checks=$HERE/../checks
  verbose=0 dry=0 mode=lint
  while [ $# -gt 0 ]; do
    case $1 in
      -h | --help) usage; return 0 ;;
      --verbose) verbose=1; shift ;;
      --dry-run) dry=1; shift ;;
      --drift) mode=drift; shift ;;
      --root) [ $# -ge 2 ] || usage_error "missing value for --root"; root=$2; shift 2 ;;
      --checks) [ $# -ge 2 ] || usage_error "missing value for --checks"; checks=$2; shift 2 ;;
      --) shift; break ;;
      -*) usage_error "unknown option: $1" ;;
      *) break ;;
    esac
  done
  [ -d "$root" ] || usage_error "not a folder: $root"
  [ -d "$checks" ] || usage_error "not a folder: $checks"
  root=$(CDPATH='' cd -- "$root" && pwd)
  checks=$(CDPATH='' cd -- "$checks" && pwd)
  tmp=$(mktemp -d) || die "mktemp failed"
  trap 'rm -rf "$tmp"' EXIT
  AIDE_LINT_CACHE=$tmp
  export AIDE_LINT_CACHE
  if [ "$mode" = drift ]; then
    [ $# -eq 0 ] || usage_error "--drift takes no FILE"
    drift
    return
  fi
  : > "$tmp/review"
  : > "$tmp/notes"
  checked=0 pass=0 fail=0 explicit=0 ran=0 nocheck=0
  if [ $# -gt 0 ]; then
    for a in "$@"; do
      [ -e "$a" ] || usage_error "not found: $a"
      lint_arg "$a"
    done
  else
    discover > "$tmp/files"
    while IFS= read -r a <&3; do lint_path "$a"; done 3< "$tmp/files"
  fi
  review=$(LC_ALL=C sort -u "$tmp/review" | sort -k1.2n | tr '\n' ' ')
  notes=$(wc -l < "$tmp/notes" | tr -d ' ')
  [ "$notes" -eq 0 ] || LC_ALL=C sort -u "$tmp/notes"
  [ -z "$review" ] || printf 'REVIEW %s\n' "${review% }"
  printf 'checked=%s pass=%s fail=%s review=%s\n' "$checked" "$pass" "$fail" "$(( $(printf '%s' "$review" | wc -w | tr -d ' ') + notes ))"
  [ "$fail" -eq 0 ] && [ "$nocheck" -eq 0 ]
}

main "$@"
