#!/bin/sh
# shellcheck disable=SC2016 # the patterns are literal text of the checked file
# rules: R57
# f, root and rel are set by setup in lib.sh.
# shellcheck disable=SC2154
set -eu
# shellcheck source=/dev/null
. "$(dirname -- "$0")/../lib.sh"
setup "$@"
[ -f "$f" ] || na
case $rel in .agents/skills/aide-*/scripts/*.sh) ;; *) na ;; esac
head -n 1 "$f" | grep -qx '#!/bin/sh\|#!/usr/bin/env sh' || fail "shebang is not #!/bin/sh"
# Bash-only forms: [[ ]], local, here-strings and ${x,,}. awk sub() calls are skipped.
hit=$(grep -n '\(^\|[ \t;&|(]\)\[\[ \|^[[:space:]]*local \|<<<\|\${[A-Za-z_]*,,}' "$f" | grep -v "sub(" | head -n 1 || :)
[ -z "$hit" ] || fail "bash-only form at line ${hit%%:*}"
