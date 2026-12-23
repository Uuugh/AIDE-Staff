#!/bin/sh
# shellcheck disable=SC2154 # the aide_ variables come from paths.sh
# requirements.sh - the only reader and writer of requirements.tsv (POSIX sh; needs awk, grep).
set -eu

HERE=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
FILE=${AIDE_REQUIREMENTS_FILE:-$HERE/requirements.tsv}
# shellcheck source=/dev/null
. "$(dirname -- "$0")/../../aide-core/scripts/paths.sh"
DECISIONS=$aide_decisions
TAB=$(printf '\t')

usage() {
  cat <<'USAGE'
Usage: requirements.sh COMMAND [ARGS]

Rules that AIDE agents and skills must follow, in requirements.tsv.
Columns (tab-separated, header first): id, text, reason, applies_to, status, retired, validate.
validate: comma list of KIND/NAME, a check script or ready tool of aide-core-skill-lint. Empty: no validate.

Commands:
  list [--for TARGET] [--all]   Active rules. With --for: only rules whose applies_to
                                has TARGET or "all". With --all: retired rules too.
  add --text T --reason R --applies-to A [--check C]
                                Add an active rule and print its id (R1, R2, ...).
                                A is all, skill, agent, a script or a file name; comma list allowed.
  retire ID --decision Dn       Set status=retired and the decision id. A rule is never deleted.
  retarget OLD NEW --decision Dn
                                Replace the target OLD with NEW (comma list) in
                                applies_to of the active rules. Text is not changed.
  setcheck ID C                 Set the check of a rule. C "" clears it.
  checks [--for T[,T]]          Active rules as id, tab, check. --for as in list.
  show ID                       Print one rule. Exit 1 if missing.
  check                         Validate the file. Exit 1 and print each problem.

Exit codes: 0 ok, 1 runtime problem, 2 usage error. One writer at a time.
USAGE
}

die() { printf 'requirements.sh: %s\n' "$*" >&2; exit 1; }
usage_error() { printf 'requirements.sh: %s\n' "$*" >&2; printf 'Try: requirements.sh --help\n' >&2; exit 2; }

need_file() { [ -f "$FILE" ] || die "missing $FILE"; }

# no_ctl NAME VALUE : non-empty, no tab, newline or CR
no_ctl() {
  [ -n "$2" ] || usage_error "$1 must not be empty"
  case $2 in
    *"$TAB"*) usage_error "$1 must not contain a tab" ;;
    *'
'*) usage_error "$1 must not contain a newline" ;;
    *"$(printf '\r')"*) usage_error "$1 must not contain a CR" ;;
  esac
}

# check_value VALUE : empty, or comma list of KIND/NAME
check_value() {
  case $1 in
    '') return 0 ;;
    *[!A-Za-z0-9._,/-]*|,*|*,|*,,*) usage_error "bad check: $1" ;;
  esac
  printf '%s\n' "$1" | tr ',' '\n' | grep -qv '^[a-z0-9-]\{1,\}/[A-Za-z0-9_-][A-Za-z0-9._-]*$' &&
    usage_error "bad check, use KIND/NAME: $1"
  return 0
}

# add the validate column to a file that has the six old columns
ensure_column() {
  [ "$(awk -F'\t' 'NR == 1 { print NF; exit }' "$FILE")" = 6 ] || return 0
  tmp=$(mktemp "$FILE.XXXXXX")
  awk -F'\t' -v OFS='\t' '{ $7 = (NR == 1) ? "validate" : ""; print }' "$FILE" > "$tmp"
  cat "$tmp" > "$FILE"
  rm -f "$tmp"
}

# norm_id VALUE : accept 3 or R3, print R3
norm_id() {
  v=${1#R}
  case $v in
    ''|*[!0-9]*) usage_error "bad id: $1" ;;
  esac
  printf 'R%s\n' "$v"
}

cmd_list() {
  target='' all=0
  while [ $# -gt 0 ]; do
    case $1 in
      --for) [ $# -ge 2 ] || usage_error "--for needs a value"; target=$2; shift 2 ;;
      --all) all=1; shift ;;
      *) usage_error "list: unknown argument: $1" ;;
    esac
  done
  need_file
  awk -F'\t' -v t="$target" -v all="$all" '
    NR == 1 { next }
    all == 0 && $5 != "active" { next }
    t != "" {
      n = split($4, a, ","); ok = 0
      for (i = 1; i <= n; i++) if (a[i] == t || a[i] == "all") ok = 1
      if (!ok) next
    }
    { s = ($5 == "active") ? "" : " (" $5 " " $6 ")"
      printf "%s [%s]%s %s\n", $1, $4, s, $2 }
  ' "$FILE"
}

cmd_add() {
  aide_need_writable "$FILE"
  text='' reason='' applies='' check=''
  while [ $# -gt 0 ]; do
    case $1 in
      --text) [ $# -ge 2 ] || usage_error "--text needs a value"; text=$2; shift 2 ;;
      --reason) [ $# -ge 2 ] || usage_error "--reason needs a value"; reason=$2; shift 2 ;;
      --applies-to) [ $# -ge 2 ] || usage_error "--applies-to needs a value"; applies=$2; shift 2 ;;
      --check) [ $# -ge 2 ] || usage_error "--check needs a value"; check=$2; shift 2 ;;
      *) usage_error "add: unknown argument: $1" ;;
    esac
  done
  no_ctl --text "$text"; no_ctl --reason "$reason"; no_ctl --applies-to "$applies"
  case $applies in
    *[!A-Za-z0-9._,-]*|,*|*,|*,,*) usage_error "--applies-to: use all, skill, agent, a script or a file name, comma separated" ;;
  esac
  check_value "$check"
  need_file
  ensure_column
  id=$(awk -F'\t' 'NR > 1 { n = substr($1, 2) + 0; if (n > m) m = n } END { print "R" m + 1 }' "$FILE")
  printf '%s\t%s\t%s\t%s\tactive\t\t%s\n' "$id" "$text" "$reason" "$applies" "$check" >> "$FILE"
  printf '%s\n' "$id"
}

cmd_retire() {
  aide_need_writable "$FILE"
  [ $# -ge 1 ] || usage_error "retire needs an ID"
  id=$(norm_id "$1"); shift
  dec=''
  while [ $# -gt 0 ]; do
    case $1 in
      --decision) [ $# -ge 2 ] || usage_error "--decision needs a value"; dec=$2; shift 2 ;;
      *) usage_error "retire: unknown argument: $1" ;;
    esac
  done
  case $dec in
    D[0-9]*) case ${dec#D} in *[!0-9]*) usage_error "bad decision id: $dec" ;; esac ;;
    *) usage_error "retire needs --decision Dn" ;;
  esac
  need_file
  awk -F'\t' -v id="$id" '$1 == id && $5 == "active" { f = 1 } END { exit !f }' "$FILE" \
    || die "$id not found or not active"
  tmp=$(mktemp "$FILE.XXXXXX")
  trap 'rm -f "$tmp"' EXIT
  awk -F'\t' -v OFS='\t' -v id="$id" -v d="$dec" \
    'NR > 1 && $1 == id { $5 = "retired"; $6 = d } { print }' "$FILE" > "$tmp"
  cat "$tmp" > "$FILE"
  printf '%s retired by %s\n' "$id" "$dec"
}

cmd_retarget() {
  aide_need_writable "$FILE"
  { [ $# -eq 4 ] && [ "$3" = --decision ]; } || usage_error "use: retarget OLD NEW --decision Dn"
  old=$1; new=$2; dec=$4
  case $old in ''|*[!A-Za-z0-9._-]*) usage_error "bad target: $old" ;; esac
  case $new in ''|*[!A-Za-z0-9._,-]*|,*|*,|*,,*) usage_error "bad target: $new" ;; esac
  case $dec in
    D[0-9]*) case ${dec#D} in *[!0-9]*) usage_error "bad decision id: $dec" ;; esac ;;
    *) usage_error "retarget needs --decision Dn" ;;
  esac
  need_file
  [ -f "$DECISIONS" ] || die "missing $DECISIONS"
  awk -F'\t' -v d="$dec" '$1 == d { f = 1 } END { exit !f }' "$DECISIONS" \
    || die "$dec is not in decisions.tsv"
  tmp=$(mktemp "$FILE.XXXXXX")
  trap 'rm -f "$tmp"' EXIT
  awk -F'\t' -v OFS='\t' -v old="$old" -v new="$new" '
    NR > 1 && $5 == "active" {
      n = split($4, a, ","); hit = 0
      for (i = 1; i <= n; i++) if (a[i] == old) hit = 1
      if (hit) {
        out = ""; split("", seen)
        for (i = 1; i <= n; i++) {
          m = split(a[i] == old ? new : a[i], b, ",")
          for (j = 1; j <= m; j++) if (!(b[j] in seen)) { seen[b[j]] = 1; out = out (out == "" ? "" : ",") b[j] }
        }
        $4 = out; c++
      }
    }
    { print }
    END { printf "%d rules changed\n", c + 0 > "/dev/stderr" }
  ' "$FILE" > "$tmp"
  cat "$tmp" > "$FILE"
}

cmd_setcheck() {
  aide_need_writable "$FILE"
  [ $# -eq 2 ] || usage_error "use: setcheck ID CHECK"
  id=$(norm_id "$1"); check_value "$2"
  need_file
  awk -F'\t' -v id="$id" '$1 == id { f = 1 } END { exit !f }' "$FILE" || die "$id not found"
  ensure_column
  tmp=$(mktemp "$FILE.XXXXXX")
  trap 'rm -f "$tmp"' EXIT
  awk -F'\t' -v OFS='\t' -v id="$id" -v c="$2" 'NR > 1 && $1 == id { $7 = c } { print }' "$FILE" > "$tmp"
  cat "$tmp" > "$FILE"
}

cmd_checks() {
  target=''
  if [ $# -gt 0 ]; then
    { [ $# -eq 2 ] && [ "$1" = --for ]; } || usage_error "use: checks [--for T[,T]]"
    target=$2
  fi
  need_file
  awk -F'\t' -v t="$target" '
    BEGIN { m = split(t, w, ","); for (i = 1; i <= m; i++) want[w[i]] = 1 }
    NR == 1 || $5 != "active" { next }
    t != "" {
      n = split($4, a, ","); ok = 0
      for (i = 1; i <= n; i++) if (a[i] in want || a[i] == "all") ok = 1
      if (!ok) next
    }
    { printf "%s\t%s\n", $1, $7 }
  ' "$FILE"
}

cmd_show() {
  [ $# -eq 1 ] || usage_error "show needs one ID"
  id=$(norm_id "$1")
  need_file
  awk -F'\t' -v id="$id" '
    NR > 1 && $1 == id { f = 1
      printf "id:         %s\ntext:       %s\nreason:     %s\napplies_to: %s\nstatus:     %s\nretired:    %s\nvalidate:   %s\n", $1, $2, $3, $4, $5, $6, $7 }
    END { exit !f }
  ' "$FILE" || die "$id not found"
}

cmd_check() {
  [ $# -eq 0 ] || usage_error "check takes no arguments"
  need_file
  ids=''
  if [ -f "$DECISIONS" ]; then
    ids=$(awk -F'\t' 'NR > 1 { print $1 }' "$DECISIONS")
  fi
  have_dec=0; [ -f "$DECISIONS" ] && have_dec=1
  rule_ids=$(awk -F'\t' 'NR > 1 { print $1 }' "$FILE")
  awk -F'\t' -v have="$have_dec" -v idlist="$ids" -v rlist="$rule_ids" '
    BEGIN { n = split(idlist, x, "\n"); for (i = 1; i <= n; i++) dec[x[i]] = 1
            m = split(rlist, y, "\n"); for (i = 1; i <= m; i++) rid[y[i]] = 1; bad = 0 }
    function err(m) { printf "line %d: %s\n", NR, m; bad = 1 }
    NR == 1 {
      if ($0 == "id\ttext\treason\tapplies_to\tstatus\tretired") cols = 6
      else if ($0 == "id\ttext\treason\tapplies_to\tstatus\tretired\tvalidate") cols = 7
      else { cols = 7; err("bad header") }
      next
    }
    {
      if (NF != cols) { err("expected " cols " columns, got " NF); next }
      if ($1 !~ /^R[0-9]+$/) err("bad id: " $1)
      else if ($1 in seen) err("duplicate id " $1)
      seen[$1] = 1
      if ($2 == "") err($1 " has empty text")
      t = $2 " " $3; gsub(/[^A-Za-z0-9]+/, " ", t); nw = split(t, w, " ")
      for (i = 1; i <= nw; i++) if (w[i] ~ /^R[0-9]+$/ && !(w[i] in rid)) err($1 " names " w[i] ", which is not a rule")
      if ($4 == "") err($1 " has empty applies_to")
      if ($5 == "active") {
        if ($3 == "") err($1 " is active and has no reason")
        if ($6 != "") err($1 " is active but has a retired value")
      } else if ($5 == "retired") {
        if ($6 !~ /^D[0-9]+$/) err($1 " is retired and has no decision id")
        else if (have && !($6 in dec)) err($1 " decision " $6 " not in decisions.tsv")
      } else err($1 " has bad status: " $5)
    }
    END { exit bad }
  ' "$FILE" || { printf 'check: FAIL\n' >&2; exit 1; }
  printf 'check: ok\n'
}

[ $# -ge 1 ] || usage_error "missing command"
cmd=$1; shift
case $cmd in
  -h|--help|help) usage ;;
  list) cmd_list "$@" ;;
  add) cmd_add "$@" ;;
  retire) cmd_retire "$@" ;;
  retarget) cmd_retarget "$@" ;;
  show) cmd_show "$@" ;;
  setcheck) cmd_setcheck "$@" ;;
  checks) cmd_checks "$@" ;;
  check) cmd_check "$@" ;;
  *) usage_error "unknown command: $cmd" ;;
esac
