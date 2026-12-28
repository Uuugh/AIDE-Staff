#!/bin/sh
# rules: R256
# Fails for each Python def or class with no comment: a docstring, a # line above, or a # on the same line.
# Blocks inside functions are judged by the reader, not here.
# f, root and rel are set by setup in lib.sh.
# shellcheck disable=SC2154
set -eu
# shellcheck source=/dev/null
. "$(dirname -- "$0")/../lib.sh"
setup "$@"
[ -f "$f" ] || na
case $rel in *.py) ;; *) na ;; esac
case $rel in */test_*.py) na ;; esac
miss=$(awk '
  # Close a def that waits for its docstring: it is a miss if the next code line is not a docstring.
  function settle(line) {
    if (line ~ /^[ \t]*[rRbBuU]?("""|'"'''"'|"|'"'"')/) { pend = 0; return }
    out = out (out == "" ? "" : "; ") "line " pl ": " pn; pend = 0
  }
  {
    raw = $0
    if (pend && hdr) {
      t = raw; sub(/[ \t]*#.*$/, "", t)
      if (t ~ /:[ \t]*$/) hdr = 0
      next
    }
    if (pend) {
      if (raw ~ /^[ \t]*$/) next
      settle(raw)
    }
    if (raw ~ /^[ \t]*(async[ \t]+)?(def|class)[ \t]+[A-Za-z_]/) {
      n = raw; sub(/^[ \t]*(async[ \t]+)?/, "", n); sub(/[ \t]*[(:].*$/, "", n)
      body = raw; sub(/[ \t]*#.*$/, "", body)
      if (cmt || raw ~ /#/) { cmt = 0; next }
      pend = 1; pl = NR; pn = n
      hdr = (body ~ /:[ \t]*$/) ? 0 : 1
      if (body ~ /\)[ \t]*(->[^:]*)?:[ \t]*[^ \t]/) { hdr = 0; pend = 0; out = out (out == "" ? "" : "; ") "line " pl ": " pn }
      next
    }
    # The shebang on line 1 is not a comment for the def below it.
    if (raw ~ /^[ \t]*#/) { if (!(NR == 1 && raw ~ /^#!/)) cmt = 1; next }
    if (raw ~ /^[ \t]*@/) next
    cmt = 0
  }
  END { if (pend) { out = out (out == "" ? "" : "; ") "line " pl ": " pn } print out }
' "$f")
[ -z "$miss" ] || fail "missing comment: $miss"
