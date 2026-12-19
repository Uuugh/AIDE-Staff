#!/bin/sh
# rules: R188
# f, root and rel are set by setup in lib.sh.
# shellcheck disable=SC2154
set -eu
# shellcheck source=/dev/null
. "$(dirname -- "$0")/../lib.sh"
setup "$@"
[ -f "$f" ] || na
REQ=$root/.agents/skills/aide-requirements/scripts/requirements.sh
[ -f "$REQ" ] || fail "requirements.sh is missing"
# The check column of requirements.tsv must be valid; requirements.sh check validates it.
sh "$REQ" check >/dev/null 2>&1 || fail "requirements.sh check fails"
