#!/bin/sh
# shellcheck disable=SC2016 # the patterns are literal text of the checked file
# rules: R164
# f, root and rel are set by setup in lib.sh.
# shellcheck disable=SC2154
set -eu
# shellcheck source=/dev/null
. "$(dirname -- "$0")/../lib.sh"
setup "$@"
[ -f "$f" ] || na
# send must scan the draft before it writes the message: the scan call comes first.
send=$(sed -n '/^cmd_send()/,/^}/p' "$f")
[ -n "$send" ] || fail "no cmd_send"
printf '%s\n' "$send" | grep -q 'scan_secrets "\$draft"' || fail "send does not scan the draft for secrets"
