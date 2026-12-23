#!/bin/sh
# shellcheck disable=SC2015 # ok() always succeeds, so A && ok || bad is safe
# test-handoff.sh - tests for handoff.sh. Always uses a temp AIDE_AGENTS_DIR.
# Shell: POSIX sh. Needs: mktemp, grep, ls, sleep.
set -eu
here=$(cd -- "$(dirname -- "$0")" && pwd)
H="$here/handoff.sh"
T=$(mktemp -d) || exit 1
trap 'rm -rf -- "$T"' EXIT
AIDE_AGENTS_DIR=$T
export AIDE_AGENTS_DIR
unset OPENCODE_SESSION_ID || true
[ -n "$AIDE_AGENTS_DIR" ] && [ "$AIDE_AGENTS_DIR" != / ] || { echo "unsafe dir"; exit 1; }
fails=0
ok() { printf 'PASS %s\n' "$1"; }
bad() { printf 'FAIL %s\n' "$1"; fails=$((fails + 1)); }

# 1. backward compatible: existing single file, no session
printf '# Handoff: aide-assistant\n\nSaved: 2026-01-01 10:00. x\n\n## Goal\n\n- legacy\n' > "$T/aide-assistant-handoff.md"
sh "$H" show 2>/dev/null | grep -q '^- legacy$' && ok "show reads existing single-file handoff" || bad "legacy show"
sh "$H" set Goal legacy2 >/dev/null && grep -q '^- legacy2$' "$T/aide-assistant-handoff.md" && ok "set edits single file with no session" || bad "legacy set"

# 2. two sessions do not collide
sh "$H" --session ses_A init >/dev/null
sh "$H" --session ses_B init >/dev/null
sh "$H" --session ses_A set Goal alpha >/dev/null
sh "$H" --session ses_B set Goal beta >/dev/null
a=$(sh "$H" --session ses_A show); b=$(sh "$H" --session ses_B show)
case $a in *alpha*) case $a in *beta*) bad "A sees B" ;; *) ok "session A keeps its own Goal" ;; esac ;; *) bad "A lost data" ;; esac
case $b in *beta*) case $b in *alpha*) bad "B sees A" ;; *) ok "session B keeps its own Goal" ;; esac ;; *) bad "B lost data" ;; esac
grep -q '^- legacy2$' "$T/aide-assistant-handoff.md" && ok "single file untouched by session saves" || bad "single file clobbered"

# 3. env var picks the session; list shows all
OPENCODE_SESSION_ID=ses_C sh "$H" init >/dev/null
[ -f "$T/aide-assistant-handoff--ses_C.md" ] && ok "OPENCODE_SESSION_ID keys the file" || bad "env session"
n=$(sh "$H" list | grep -c .)
[ "$n" -eq 4 ] && ok "list shows 4 files" || bad "list count $n"

# 4. show with no session / unknown session gives the newest file
sleep 1; sh "$H" --session ses_B set Next newest >/dev/null
sh "$H" show 2>/dev/null | grep -q '^Session: ses_B$' && ok "show without session prints newest" || bad "newest"
sh "$H" --session ses_Z show 2>/dev/null | grep -q '^Session: ses_B$' && ok "unknown session falls back to newest" || bad "fallback"

# 5. bad session id is a usage error (exit 2)
rc=0; sh "$H" --session 'a/b' show >/dev/null 2>&1 || rc=$?
[ "$rc" -eq 2 ] && ok "bad session id exits 2" || bad "bad id rc=$rc"

printf '%s failure(s)\n' "$fails"
[ "$fails" -eq 0 ]
