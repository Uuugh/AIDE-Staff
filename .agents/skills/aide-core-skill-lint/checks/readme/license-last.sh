#!/bin/sh
# rules: R133
# f, root and rel are set by setup in lib.sh.
# shellcheck disable=SC2154
set -eu
# shellcheck source=/dev/null
. "$(dirname -- "$0")/../lib.sh"
setup "$@"
[ -f "$f" ] || na
grep -q '^## License *$' "$f" || na
last=$(grep '^## ' "$f" | tail -n 1)
[ "$last" = '## License' ] || fail "License is not the last section (last is '$last')"
