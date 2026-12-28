#!/bin/sh
# rules: R256
# Fails for each shell function with no # line directly above it and no # on the same line.
# Blocks inside functions are judged by the reader, not here.
# f, root and rel are set by setup in lib.sh.
# shellcheck disable=SC2154
set -eu
# shellcheck source=/dev/null
. "$(dirname -- "$0")/../lib.sh"
setup "$@"
[ -f "$f" ] || na
case $rel in *.sh) ;; *) na ;; esac
miss=$(awk '
  {
    # A function head is NAME() or function NAME at the start of a line.
    if ($0 ~ /^[ \t]*(function[ \t]+)?[A-Za-z_][A-Za-z0-9_]*[ \t]*\(\)/) {
      n = $0; sub(/^[ \t]*(function[ \t]+)?/, "", n); sub(/[ \t]*\(\).*$/, "", n)
      if (!prev && $0 !~ /#/) out = out (out == "" ? "" : "; ") "line " NR ": " n "()"
    }
    # The shebang on line 1 is not a comment for the function below it.
    prev = ($0 ~ /^[ \t]*#/) && !(NR == 1 && $0 ~ /^#!/)
  }
  END { print out }
' "$f")
[ -z "$miss" ] || fail "missing comment: $miss"
