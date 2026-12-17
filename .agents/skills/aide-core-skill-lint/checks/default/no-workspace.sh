#!/bin/sh
# rules: R231
# f, root and rel are set by setup in lib.sh.
# shellcheck disable=SC2154
set -eu
# shellcheck source=/dev/null
. "$(dirname -- "$0")/../lib.sh"
setup "$@"
[ -f "$f" ] || na
case $f in *.sh | *.py | *.md | *.txt | *.toml) ;; *) na ;; esac
case $rel in
  */paths.sh | *handoff* | *.tsv | */old-* | */anthropic-*) na ;;
esac
fixed=/work'space'
n=$(grep -n -m 1 -- "$fixed" "$f" | cut -d: -f1)
[ -z "$n" ] || fail "line $n hardcodes $fixed; use paths.sh or a path relative to the office root"
