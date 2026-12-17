# Prose checks of lint-common.sh. Variable want: reason, caps, aide or sentence.
function words(t,   a) { return split(t, a, " ") }
function sentences(t, ln, ex,   rest, n, piece, m) {
  rest = t
  while (rest != "") {
    if (match(rest, /[.!?]([ \t]|$)/)) { piece = substr(rest, 1, RSTART); rest = substr(rest, RSTART + RLENGTH) }
    else { piece = rest; rest = "" }
    n = words(piece)
    if (n > 25) { if (want == "sentence") printf "line %d: sentence of %d words (limit 25)\n", ln, n }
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
  if (isb && inrules && raw !~ /Reason:/) { if (want == "reason") printf "line %d: rule has no Reason\n", FNR }
  t = raw
  gsub(/`[^`]*`/, "", t)
  gsub(/[^ \t]*\/[^ \t]*/, "", t)
  # capital words
  u = t
  gsub(/[^A-Za-z0-9]/, " ", u)
  nu = split(u, uw, " ")
  for (i = 1; i <= nu; i++) {
    if (uw[i] ~ /^[A-Z][A-Z][A-Z][A-Z]+$/ && !(uw[i] in allowed)) {
      if (want == "caps") printf "line %d: capital word %s\n", FNR, uw[i]
    }
  }
  # aide as a word
  if (t ~ /(^|[^A-Za-z0-9_-])[Aa]ide([^A-Za-z0-9_-]|$)/) {
    if (want == "aide") printf "line %d: write AIDE, not aide\n", FNR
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
END { flush_carry() }
