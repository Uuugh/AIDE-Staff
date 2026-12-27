#!/bin/sh
# citecheck.sh - heuristic check that report lines cite sources sources.
# Shell: POSIX sh. Needs: awk.
set -eu

usage() {
  cat <<'EOF'
Note: scribe.sh lint (aide-core-skill-scribe) replaces this script.
Usage: citecheck.sh --dir DIR REPORT.md
Checks every substantive line of REPORT.md for a [S<number>] citation that
exists in DIR/sources.tsv.
Skipped: blank lines, headings (#), table separator rows, lines shorter than
25 characters, and lines containing the marker (unverified).
This is a heuristic, not proof the claim is supported by the source.
Exit: 0 clean, 1 problems found or runtime failure, 2 usage error.
EOF
}

usage_error() { printf 'citecheck.sh: %s\n' "$*" >&2; usage >&2; exit 2; }
die() { printf 'citecheck.sh: %s\n' "$*" >&2; exit 1; }

main() {
  dir=''; report=''
  while [ $# -gt 0 ]; do
    case $1 in
      -h|--help) usage; return 0 ;;
      --dir) [ $# -ge 2 ] || usage_error "missing value for --dir"; dir=$2; shift 2 ;;
      --dir=*) dir=${1#*=}; shift ;;
      --) shift; break ;;
      -*) usage_error "unknown option: $1" ;;
      *) [ -z "$report" ] || usage_error "unexpected argument: $1"; report=$1; shift ;;
    esac
  done

  [ -n "$dir" ] || usage_error "--dir is required"
  [ -n "$report" ] || usage_error "a report file is required"
  [ -f "$report" ] || die "report not found: $report"
  sources="$dir/sources.tsv"
  [ -f "$sources" ] || die "sources not found: $sources (add sources with sources.sh first)"

  L=$sources awk '
    BEGIN {
      lf = ENVIRON["L"]
      while ((getline row < lf) > 0) { split(row, a, "\t"); ids[a[1]] = 1 }
      close(lf)
    }
    /^[ \t]*$/ { next }
    /^[ \t]*#/ { next }
    /^[ \t|:-]+$/ { next }
    /\(unverified\)/ { next }
    length($0) < 25 { next }
    {
      checked++; has = 0; s = $0
      while (match(s, /\[S[0-9]+\]/)) {
        id = substr(s, RSTART + 1, RLENGTH - 2); has = 1
        if (!(id in ids)) { printf "line %d: UNKNOWN_ID %s\n", NR, id; bad++ }
        s = substr(s, RSTART + RLENGTH)
      }
      if (!has) { printf "line %d: UNCITED: %.80s\n", NR, $0; bad++ }
    }
    END {
      printf "checked=%d problems=%d\n", checked, bad + 0
      exit (bad > 0)
    }
  ' "$report"
}

main "$@"
