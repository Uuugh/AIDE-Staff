#!/bin/sh
# rules: R256
# Fails for each JavaScript function or method with no comment: a // or */ line above, or a // on the same line.
# Blocks inside functions are judged by the reader, not here.
# f, root and rel are set by setup in lib.sh.
# shellcheck disable=SC2154
set -eu
# shellcheck source=/dev/null
. "$(dirname -- "$0")/../lib.sh"
setup "$@"
[ -f "$f" ] || na
case $rel in *.js | *.mjs) ;; *) na ;; esac
miss=$(awk '
  {
    raw = $0
    # A function declaration, or a method header such as: async setup(ctx) {
    is_fn = (raw ~ /^[ \t]*(export[ \t]+)?(default[ \t]+)?(async[ \t]+)?function[ \t*]+[A-Za-z_$]/)
    is_method = (raw ~ /^[ \t]+(async[ \t]+)?[A-Za-z_$][A-Za-z0-9_$]*\([^)]*\)[ \t]*\{[ \t]*(\/\/.*)?$/ \
                 && raw !~ /^[ \t]*(if|for|while|switch|catch|else|return)[ \t(]/)
    if (is_fn || is_method) {
      n = raw; sub(/^[ \t]*/, "", n); sub(/[ \t]*[({].*$/, "", n)
      if (!cmt && raw !~ /\/\//) out = out (out == "" ? "" : "; ") "line " NR ": " n
    }
    # Remember whether this line is a comment, for the next line.
    cmt = (raw ~ /^[ \t]*\/\// || raw ~ /\*\/[ \t]*$/)
  }
  END { print out }
' "$f")
[ -z "$miss" ] || fail "missing comment: $miss"
