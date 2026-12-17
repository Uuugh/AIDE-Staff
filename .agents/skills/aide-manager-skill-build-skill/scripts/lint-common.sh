#!/bin/sh
# shellcheck disable=SC2154 # the aide_ variables come from paths.sh
# lint-common.sh - lint the shared rules of the AIDE instruction files.
# Shell: POSIX sh. Needs: awk, find, sed, sort, tr.
set -eu
# shellcheck source=/dev/null
. "$(dirname -- "$0")/../../aide-core/scripts/paths.sh"

usage() {
  cat <<'EOT'
Usage: lint-common.sh [--root DIR] [--threshold N] [--verbose]
Lints the shared rules of AGENTS.md, .agents/agents/aide-*.md (not handoffs),
.agents/skills/aide-*/SKILL.md and their references/*.md.
Frontmatter, code fences, headings and tables are skipped. Text in backticks and
words that contain a slash (paths, URLs) are not prose.
  WARN: repeated wording. Each prose line or list item of 40 characters or more
        is normalised (lowercase, punctuation, backticks and list markers
        removed, spaces collapsed). A normalised line in two or more different
        files is a WARN, and so is a pair of lines from different files whose
        word sets have a Jaccard similarity of at least N (default 0.8).
  WARN: a bullet in a section titled Rules, Build rules or "... rules" has no
        "Reason:" text.
  WARN: a word of 4 or more capital letters in prose, except: AIDE STE TOML JSON
        YAML TSV POSIX FAIL WARN TODO HTTP HTTPS URL API CLI MCP README SKILL
        AGENTS CLAUDE OPENCODE CODEX COPILOT DART.
  WARN: "aide" or "Aide" as a word in prose (write AIDE; ids such as aide-foo
        are not flagged).
  WARN: a sentence of more than 25 words in prose (STE limit). Words are counted
        between sentence ends; a backticked span counts as one word.
Not checked: meaning (two rules with different words and the same meaning),
whether a reason is a good reason, whether a rule is correct, and the rest of the
STE rules (verbs, tense, vocabulary). Judgment rules stay with the reviewer.
All checks are WARN only: it never fails.
One WARN line per finding: file:line and a 60-character excerpt.
--verbose also prints the number of files and lines compared.
Default DIR: the office root.
Exit: 0 always, 2 usage error.
EOT
}

usage_error() { printf 'lint-common.sh: %s\n' "$*" >&2; usage >&2; exit 2; }

main() {
  root=$aide_root
  thr=0.8
  verbose=0
  while [ $# -gt 0 ]; do
    case $1 in
      -h|--help) usage; return 0 ;;
      --verbose) verbose=1; shift ;;
      --root)
        [ $# -ge 2 ] || usage_error "missing value for --root"
        root=$2; shift 2 ;;
      --root=*) root=${1#*=}; shift ;;
      --threshold)
        [ $# -ge 2 ] || usage_error "missing value for --threshold"
        thr=$2; shift 2 ;;
      --threshold=*) thr=${1#*=}; shift ;;
      *) usage_error "unknown argument: $1" ;;
    esac
  done
  [ -d "$root" ] || usage_error "not found: $root"
  case $thr in
    ''|*[!0-9.]*|*.*.*) usage_error "bad threshold: $thr" ;;
  esac
  awk -v t="$thr" 'BEGIN { exit !(t + 0 > 0 && t + 0 <= 1) }' || usage_error "threshold must be above 0 and at most 1: $thr"

  list=$(mktemp) || exit 1
  out=$(mktemp) || exit 1
  prog=$(mktemp) || exit 1
  trap 'rm -f "$list" "$out" "$prog"' EXIT
  {
    [ -f "$root/AGENTS.md" ] && printf '%s\n' "$root/AGENTS.md"
    find "$root/.agents/agents" -maxdepth 1 -type f -name 'aide-*.md' ! -name '*-handoff.md' 2>/dev/null
    find "$root/.agents/skills" -path '*/aide-*/SKILL.md' -type f 2>/dev/null
    find "$root/.agents/skills" -path '*/aide-*/references/*.md' -type f 2>/dev/null
  } | sort -u > "$list" || true

  files=$(tr '\n' ' ' < "$list" | sed 's/  */ /g')
  # shellcheck disable=SC2086
  awk -v root="$root" -v thr="$thr" -v verbose="$verbose" '
    function flush_file() { infm = 0; fence = 0 }
    function short(f) { sub("^" root "/", "", f); return f }
    FNR == 1 { flush_file(); nfiles++; if ($0 == "---") infm = 1; else infm = 0; if (infm) next }
    infm { if ($0 == "---") infm = 0; next }
    /^[ \t]*(```|~~~)/ { fence = !fence; next }
    fence { next }
    /^[ \t]*#/ { next }
    /^[ \t|:-]*$/ { next }
    {
      raw = $0
      sub(/^[ \t]*([-*+]|[0-9]+[.)])[ \t]+/, "", raw)
      if (length(raw) < 40) next
      s = tolower(raw)
      gsub(/[^a-z0-9 \t]/, " ", s)
      gsub(/[ \t]+/, " ", s)
      sub(/^ /, "", s); sub(/ $/, "", s)
      if (length(s) < 40) next
      n++
      file[n] = FILENAME; ln[n] = FNR; norm[n] = s; ex[n] = substr(raw, 1, 60)
      nw = split(s, w, " ")
      delete seen
      cnt = 0
      for (i = 1; i <= nw; i++) if (!(w[i] in seen)) { seen[w[i]] = 1; cnt++; words[n, cnt] = w[i] }
      wc[n] = cnt
    }
    END {
      checked = n; warn = 0
      # exact groups
      for (i = 1; i <= n; i++) {
        if (!(norm[i] in first)) { first[norm[i]] = i; continue }
        g[norm[i]] = g[norm[i]] " " short(file[i]) ":" ln[i]
        gfile[norm[i]] = gfile[norm[i]] " " file[i]
      }
      for (k in first) if (k in g) {
        i = first[k]
        nf = split(gfile[k] " " file[i], fl, " ")
        diff = 0
        for (a = 1; a <= nf; a++) if (fl[a] != file[i]) diff = 1
        if (!diff) continue
        printf "WARN  same line in%s %s:%d: \"%s\"\n", g[k], short(file[i]), ln[i], ex[i]
        warn++
        dup[k] = 1
      }
      # near-identical pairs, different files, not exact
      for (i = 1; i <= n; i++) {
        delete a_set
        for (x = 1; x <= wc[i]; x++) a_set[words[i, x]] = 1
        for (j = i + 1; j <= n; j++) {
          if (file[i] == file[j] || norm[i] == norm[j]) continue
          lo = wc[i] < wc[j] ? wc[i] : wc[j]; hi = wc[i] < wc[j] ? wc[j] : wc[i]
          if (lo / hi < thr) continue
          inter = 0
          for (x = 1; x <= wc[j]; x++) if (words[j, x] in a_set) inter++
          sim = inter / (wc[i] + wc[j] - inter)
          if (sim >= thr) {
            printf "WARN  near-identical (%.2f) %s:%d and %s:%d: \"%s\"\n", sim, short(file[i]), ln[i], short(file[j]), ln[j], ex[i]
            warn++
          }
        }
      }
      if (verbose) printf "ok    compared %d lines in %d files\n", n, nfiles
      printf "checked=%d fail=0 warn=%d\n", checked, warn
    }' $files /dev/null > "$out"
  cat > "$prog" <<'AWK'
function short(f) { sub("^" root "/", "", f); return f }
function words(t,   a) { return split(t, a, " ") }
function sentences(t, ln, ex,   rest, n, piece, m) {
  rest = t
  while (rest != "") {
    if (match(rest, /[.!?]([ \t]|$)/)) { piece = substr(rest, 1, RSTART); rest = substr(rest, RSTART + RLENGTH) }
    else { piece = rest; rest = "" }
    n = words(piece)
    if (n > 25) { printf "WARN  %s:%d: sentence of %d words (limit 25): \"%s\"\n", short(FILENAME), ln, n, ex; nw++ }
  }
}
function flush_carry() { if (carry != "") { sentences(carry, cln, cex); carry = "" } }
FNR == 1 { flush_carry(); infm = ($0 == "---"); fence = 0; inrules = 0; if (infm) next }
infm { if ($0 == "---") infm = 0; next }
/^[ \t]*(```|~~~)/ { flush_carry(); fence = !fence; next }
fence { next }
/^#/ {
  flush_carry()
  t = $0; sub(/^#+[ \t]*/, "", t)
  inrules = (t ~ /[Rr]ules[ \t]*$/)
  next
}
/^[ \t]*\|/ { flush_carry(); next }
/^[ \t]*$/ { flush_carry(); next }
{
  raw = $0
  isb = (raw ~ /^[ \t]*([-*+]|[0-9]+[.)])[ \t]+/)
  if (isb) flush_carry()
  sub(/^[ \t]*([-*+]|[0-9]+[.)])[ \t]+/, "", raw)
  ex = substr(raw, 1, 60)
  if (isb && inrules && raw !~ /Reason:/) { printf "WARN  %s:%d: rule has no Reason: \"%s\"\n", short(FILENAME), FNR, ex; nw++ }
  t = raw
  gsub(/`[^`]*`/, "", t)
  gsub(/[^ \t]*\/[^ \t]*/, "", t)
  # capital words
  u = t
  gsub(/[^A-Za-z0-9]/, " ", u)
  nu = split(u, uw, " ")
  for (i = 1; i <= nu; i++) {
    if (uw[i] ~ /^[A-Z][A-Z][A-Z][A-Z]+$/ && !(uw[i] in allowed)) {
      printf "WARN  %s:%d: capital word %s: \"%s\"\n", short(FILENAME), FNR, uw[i], ex; nw++
    }
  }
  # aide as a word
  if (t ~ /(^|[^A-Za-z0-9_-])[Aa]ide([^A-Za-z0-9_-]|$)/) {
    printf "WARN  %s:%d: write AIDE, not aide: \"%s\"\n", short(FILENAME), FNR, ex; nw++
  }
  # sentence length: a backticked span counts as one word
  c = raw
  gsub(/`[^`]*`/, "X", c)
  if (carry == "") { cln = FNR; cex = ex }
  carry = (carry == "" ? c : carry " " c)
  if (c ~ /[.!?][ \t]*$/) flush_carry()
}
BEGIN {
  n = split("AIDE STE TOML JSON YAML TSV POSIX FAIL WARN TODO HTTP HTTPS URL API CLI MCP README SKILL AGENTS CLAUDE OPENCODE CODEX COPILOT DART", al, " ")
  for (i = 1; i <= n; i++) allowed[al[i]] = 1
}
END { flush_carry(); printf "checked=0 fail=0 warn=%d\n", nw + 0 }
AWK
  # shellcheck disable=SC2086
  awk -v root="$root" -f "$prog" $files /dev/null >> "$out"
  checked=0
  warn=0
  while IFS= read -r line; do
    case $line in
      checked=*" fail=0 warn="*)
        c=${line#checked=}; c=${c%% *}
        w=${line#*warn=}
        checked=$((checked + c)); warn=$((warn + w)) ;;
      *) printf '%s\n' "$line" ;;
    esac
  done < "$out"
  printf 'checked=%s fail=0 warn=%s\n' "$checked" "$warn"
}

main "$@"
