#!/bin/sh
# test-commit-repos.sh - checks which repos aide_sources lists, in a temporary HOME.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
fail=0
mk() { mkdir -p "$tmp/projects/$1/.git"; }
list() { HOME=$tmp sh -c '. "$1"; aide_sources' sh "$here/paths.sh" | sed "s|$tmp/projects/||" | tr '\n' ' '; }
check() {
  got=$(list)
  if [ "$got" = "$2" ]; then echo "ok: $1"; else echo "FAIL: $1: got '$got' want '$2'"; fail=1; fi
}
mkdir -p "$tmp/projects"
check "empty projects lists nothing" ""
mk AIDE-Staff
check "only AIDE-Staff" "AIDE-Staff "
mk AIDE-Office
check "both listed" "AIDE-Staff AIDE-Office "
rm -rf "$tmp/projects/AIDE-Office"; mk AIDE
check "old AIDE fallback" "AIDE-Staff AIDE "
mk AIDE-Office
check "AIDE ignored when AIDE-Office exists" "AIDE-Staff AIDE-Office "
exit $fail
