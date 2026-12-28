#!/bin/sh
# shellcheck disable=SC2154 # the aide_ variables come from paths.sh
# lint-skills.sh - lint aide-* skills.
# Shell: POSIX sh. Needs: awk, basename, grep, sed, sort, wc, tr. Optional: shellcheck.
set -eu
# shellcheck source=/dev/null
. "$(dirname -- "$0")/../../aide-core/scripts/paths.sh"

# Print the help text: the usage, the checks and the exit codes.
usage() {
  cat <<'EOF'
Usage: lint-skills.sh [--root DIR] [--verbose] [NAME ...]
Lints the aide-* skills under DIR/.agents/skills. Default: all of them.
NAME is a skill folder name (aide-foo) or the short form (foo).
  FAIL: SKILL.md missing; frontmatter name differs from the folder name;
        name breaks the R262 pattern (1-64 chars; letters and digits, single
        underscores inside a word, hyphens only between words); description missing or over
        1024 characters; compatibility over 500 characters (a multi-line YAML
        value is joined with spaces before it is counted);
        SKILL.md over 500 lines; a file under references/
        that SKILL.md names does not exist; a script fails "sh -n" or ShellCheck.
  WARN: TODO-AIDE: markers; ShellCheck not installed.
Prints only WARN and FAIL lines plus a summary line, unless --verbose is set.
Default DIR: the office root.
Exit: 0 no failures, 1 failures, 2 usage error.
EOF
}

# Print a usage error to stderr, the help text, and exit 2.
usage_error() { printf 'lint-skills.sh: %s\n' "$*" >&2; usage >&2; exit 2; }

fail=0
warn=0
verbose=0
have_sc=0

# Print a passing check, only in verbose mode.
ok() { if [ "$verbose" -eq 1 ]; then printf 'ok    %s\n' "$*"; fi; }
# Print a failing check and count it.
bad() { printf 'FAIL  %s\n' "$*"; fail=$((fail + 1)); }
# Print a warning and count it; a warning does not fail the run.
note() { printf 'WARN  %s\n' "$*"; warn=$((warn + 1)); }

fm_value() { # file key: value from the first frontmatter block
  awk -v k="$2" '
    NR == 1 { if ($0 != "---") exit; infm = 1; next }
    infm && $0 == "---" { exit }
    infm {
      i = index($0, ":")
      if (!found && i > 0 && substr($0, 1, i - 1) == k) {
        found = 1
        v = substr($0, i + 1); sub(/^[ \t]+/, "", v); sub(/[ \t]+$/, "", v)
        if (v ~ /^[|>][+-]?[0-9]?$/) v = ""   # block scalar: text is on the next lines
        next
      }
      # indented lines after the key continue a multi-line value (joined by a space)
      if (found && $0 ~ /^[ \t]+[^ \t]/) {
        c = $0; sub(/^[ \t]+/, "", c); sub(/[ \t]+$/, "", c)
        v = (v == "" ? c : v " " c); next
      }
      if (found) exit
    }
    END {
      if (found) { gsub(/^"|"$/, "", v); print v }
    }' "$1"
}

# is_valid_name NAME: the R262 character pattern, 1-64 characters. A word is letters and
# digits with single underscores between its parts. A hyphen only separates words.
is_valid_name() {
  [ -n "$1" ] || return 1
  [ "$(printf '%s' "$1" | wc -m | tr -d ' ')" -le 64 ] || return 1
  printf '%s\n' "$1" | grep -Eq '^[A-Za-z0-9]+(_[A-Za-z0-9]+)*(-[A-Za-z0-9]+(_[A-Za-z0-9]+)*)*$'
}

check_script() { # path label
  syn='sh'
  case $(head -n 1 "$1") in *bash*) syn='bash' ;; esac
  if ! "$syn" -n "$1" 2>/dev/null; then
    bad "$2: syntax error ($syn -n)"
    return 0
  fi
  if [ "$have_sc" -eq 1 ]; then
    shell='sh'
    if head -n 1 "$1" | grep -q bash; then shell='bash'; fi
    if shellcheck -s "$shell" "$1" >/dev/null 2>&1; then
      ok "$2: syntax and ShellCheck"
    else
      bad "$2: ShellCheck findings (run: shellcheck -s $shell $1)"
    fi
  else
    ok "$2: syntax only"
  fi
}

check_refs() { # dir name file
  # Names like references/x.md that stand alone. A prefix such as other-skill/
  # means a path in another skill: skip it.
  grep -o '[A-Za-z0-9_./-]*references/[A-Za-z0-9_.-][A-Za-z0-9_./-]*' "$3" |
    sort -u > "$tmp" || true
  while IFS= read -r r; do
    case $r in references/*) ;; *) continue ;; esac
    r=$(printf '%s' "$r" | sed 's/[.]*$//')
    if [ -e "$1/$r" ]; then ok "$2: $r exists"; else bad "$2: names a missing file: $r"; fi
  done < "$tmp"
}

lint_skill() { # dir
  d=${1%/}
  name=$(basename -- "$d")
  f="$d/SKILL.md"
  if [ ! -f "$f" ]; then
    bad "$name: SKILL.md missing"
    return 0
  fi
  n=$(fm_value "$f" name)
  desc=$(fm_value "$f" description)
  if [ "$n" = "$name" ]; then ok "$name: name matches folder"; else bad "$name: frontmatter name is '$n'"; fi
  if is_valid_name "$n"; then ok "$name: name pattern"; else bad "$name: name '$n' breaks the R262 pattern (1-64 chars; letters and digits, single underscores inside a word, hyphens only between words; no leading or trailing hyphen or underscore)"; fi
  if [ -n "$desc" ]; then ok "$name: description set"; else bad "$name: description missing"; fi
  dlen=$(printf '%s' "$desc" | wc -m | tr -d ' ')
  if [ "$dlen" -le 1024 ]; then ok "$name: description $dlen chars"; else bad "$name: description has $dlen chars (limit 1024)"; fi
  compat=$(fm_value "$f" compatibility)
  clen=$(printf '%s' "$compat" | wc -m | tr -d ' ')
  if [ "$clen" -le 500 ]; then ok "$name: compatibility $clen chars"; else bad "$name: compatibility has $clen chars (limit 500)"; fi
  if grep -q 'TODO-AIDE:' "$f"; then note "$name: SKILL.md still has TODO-AIDE markers"; fi
  if grep -q '{{[A-Z_]*}}' "$f"; then note "$name: SKILL.md still has a {{PLACEHOLDER}}"; fi
  lines=$(wc -l < "$f" | tr -d ' ')
  if [ "$lines" -le 500 ]; then ok "$name: $lines lines"; else bad "$name: SKILL.md has $lines lines (limit 500). Move text to references/"; fi
  check_refs "$d" "$name" "$f"
  for s in "$d"/scripts/*.sh; do
    [ -f "$s" ] || continue
    check_script "$s" "$name/scripts/$(basename -- "$s")"
  done
}

# Read the options, lint each skill, and print the summary line.
main() {
  root=$aide_root
  while [ $# -gt 0 ]; do
    case $1 in
      -h|--help) usage; return 0 ;;
      --verbose) verbose=1; shift ;;
      --root)
        [ $# -ge 2 ] || usage_error "missing value for --root"
        root=$2; shift 2 ;;
      --root=*) root=${1#*=}; shift ;;
      --) shift; break ;;
      -*) usage_error "unknown option: $1" ;;
      *) break ;;
    esac
  done
  sdir="$root/.agents/skills"
  [ -d "$sdir" ] || usage_error "not found: $sdir"

  tmp=$(mktemp) || exit 1
  trap 'rm -f "$tmp"' EXIT

  if command -v shellcheck >/dev/null 2>&1; then have_sc=1; else note "ShellCheck is not installed: scripts are not linted"; fi

  count=0
  if [ $# -eq 0 ]; then
    for d in "$sdir"/aide-*/; do
      [ -d "$d" ] || continue
      lint_skill "$d"
      count=$((count + 1))
    done
  else
    for a in "$@"; do
      case $a in aide-*) s=$a ;; *) s="aide-$a" ;; esac
      case $s in */*|*..*) usage_error "bad skill name: $a" ;; esac
      if [ -d "$sdir/$s" ]; then
        lint_skill "$sdir/$s"
        count=$((count + 1))
      else
        bad "$s: skill folder not found"
      fi
    done
  fi
  printf 'checked=%s fail=%s warn=%s\n' "$count" "$fail" "$warn"
  [ "$fail" -eq 0 ]
}

main "$@"
