# Prose checks of lint-common.sh. Variable want: reason, caps or aide.
FNR == 1 { infm = ($0 == "---"); fence = 0; inrules = 0; if (infm) next }
infm { if ($0 == "---") infm = 0; next }
/^[ \t]*(```|~~~)/ { fence = !fence; next }
fence { next }
/^#/ {
  t = $0; sub(/^#+[ \t]*/, "", t)
  inrules = (t ~ /[Rr]ules[ \t]*$/)
  next
}
/^[ \t]*\|/ { next }
/^[ \t]*$/ { next }
{
  raw = $0
  isb = (raw ~ /^[ \t]*([-*+]|[0-9]+[.)])[ \t]+/)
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
}
BEGIN {
  n = split("AIDE YYYY STE TOML JSON YAML TSV POSIX FAIL WARN TODO HTTP HTTPS URL API CLI MCP README SKILL AGENTS CLAUDE OPENCODE CODEX COPILOT DART", al, " ")
  for (i = 1; i <= n; i++) allowed[al[i]] = 1
}
