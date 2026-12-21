#!/bin/sh
# test-backup.sh - run backup.sh and restore.sh on a fixture folder and check the results.
# Shell: POSIX sh. The fixture replaces AIDE_OFFICE, AIDE_STATE_DIR and AIDE_BACKUP_DIR, so no live path is written.
set -eu

HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
BK=$HERE/backup.sh
RS=$HERE/restore.sh
tmp=$(mktemp -d) || { printf 'test-backup.sh: mktemp failed\n' >&2; exit 1; }
cleanup() { st=$?; rm -rf -- "$tmp"; exit "$st"; }
trap cleanup EXIT
umask 077

fails=0 checks=0
check() {
  checks=$((checks + 1))
  if "$@" >/dev/null 2>&1; then
    printf 'ok   %s\n' "$*"
  else
    printf 'FAIL %s\n' "$*"
    fails=$((fails + 1))
  fi
}
# expect_status CODE CMD...: the command must exit with CODE.
expect_status() {
  want=$1; shift
  checks=$((checks + 1))
  set +e; "$@" >/dev/null 2>&1; got=$?; set -e
  if [ "$got" -eq "$want" ]; then printf 'ok   exit %s: %s\n' "$want" "$*"
  else printf 'FAIL exit %s (want %s): %s\n' "$got" "$want" "$*"; fails=$((fails + 1)); fi
}

# Fixture: an office with agents, a skill, config, secrets, and a state folder with a handoff and a db.
OFFICE=$tmp/office STATE=$tmp/state BKDIR=$tmp/backups
mkdir -p "$OFFICE/.agents/agents" "$OFFICE/.agents/skills/aide-demo-skill/scripts" "$STATE"
printf 'demo agent\n' > "$OFFICE/.agents/agents/aide-demo.md"
printf 'demo skill\n' > "$OFFICE/.agents/skills/aide-demo-skill/SKILL.md"
printf 'echo hi\n' > "$OFFICE/.agents/skills/aide-demo-skill/scripts/demo.sh"
printf 'key material\n' > "$OFFICE/.agents/skills/aide-demo-skill/api.key"
printf 'SECRET=1\n' > "$OFFICE/.agents/skills/aide-demo-skill/.env"
printf 'FIXTURE_%s=placeholder\n' 'VALUE' > "$OFFICE/.env"
printf 'mode = "fast"\n' > "$OFFICE/.agents/settings.toml"
printf 'office rules\n' > "$OFFICE/AGENTS.md"
printf 'handoff text\n' > "$STATE/aide-demo-handoff.md"
export AIDE_OFFICE="$OFFICE" AIDE_STATE_DIR="$STATE" AIDE_BACKUP_DIR="$BKDIR"
export AIDE_STAFFDB_PY="$HERE/../../aide-assistant-skill-todo/scripts/staffdb.py"

expect_status 0 sh "$BK" --help
expect_status 2 sh "$BK" --bogus
expect_status 2 sh "$BK" extra-arg
expect_status 2 sh "$RS"
expect_status 2 sh "$RS" --bogus

# Dry run: prints the plan and creates nothing.
expect_status 0 sh "$BK" --dry-run
check test ! -e "$BKDIR"

expect_status 0 sh "$BK"
ZIP=$(find "$BKDIR" -maxdepth 1 -name 'aide-backup-*.zip' | head -n 1)
check test -n "$ZIP"
check test "$(find "$BKDIR" -name '*.zip' | wc -l | tr -d ' ')" -eq 1
check test ! -e "$BKDIR"/aide-backup-*.partial

LIST=$tmp/list.txt
unzip -Z1 "$ZIP" > "$LIST"
check grep -qx 'handoffs/aide-demo-handoff.md' "$LIST"
check grep -qx 'agents/aide-demo.md' "$LIST"
check grep -qx 'skills/aide-demo-skill/SKILL.md' "$LIST"
check grep -qx 'config/AGENTS.md' "$LIST"
check grep -qx 'config/settings.toml' "$LIST"
check grep -Eq '^db/staff-.*\.db$' "$LIST"
check grep -qx 'MANIFEST.sha256' "$LIST"
checks=$((checks + 1))
if grep -Eq '(^|/)(\.env|api\.key|staff\.db)(-wal|-shm)?$' "$LIST"; then
  printf 'FAIL secret or live db in zip\n'; fails=$((fails + 1))
else printf 'ok   no secret or live db in zip\n'; fi

# Restore into a new folder: the manifest must check, and the plan must print.
R1=$tmp/restore1
expect_status 0 sh "$RS" "$ZIP" "$R1"
check test -f "$R1/MANIFEST.sha256"
check test "$(wc -l < "$R1/MANIFEST.sha256" | tr -d ' ')" -eq "$(find "$R1" -type f ! -name MANIFEST.sha256 | wc -l | tr -d ' ')"
check python3 -I -c 'import sqlite3, sys, glob; p = glob.glob(sys.argv[1] + "/db/staff-*.db")[0]; assert sqlite3.connect(p).execute("pragma integrity_check").fetchone()[0] == "ok"' "$R1"
expect_status 1 sh "$RS" "$ZIP" "$R1"

# Apply into an empty office: copies, then refuses to overwrite.
OFFICE2=$tmp/office2 STATE2=$tmp/state2
mkdir -p "$OFFICE2" "$STATE2"
expect_status 0 env AIDE_OFFICE="$OFFICE2" AIDE_STATE_DIR="$STATE2" sh "$RS" --apply "$ZIP" "$tmp/restore2"
check test -f "$STATE2/aide-demo-handoff.md"
check test -f "$OFFICE2/.agents/agents/aide-demo.md"
check test -f "$OFFICE2/.agents/skills/aide-demo-skill/SKILL.md"
check test -f "$OFFICE2/AGENTS.md"
expect_status 1 env AIDE_OFFICE="$OFFICE2" AIDE_STATE_DIR="$STATE2" sh "$RS" --apply "$ZIP" "$tmp/restore3"

# A dry run restores nothing.
OFFICE3=$tmp/office3 STATE3=$tmp/state3
mkdir -p "$OFFICE3" "$STATE3"
expect_status 0 env AIDE_OFFICE="$OFFICE3" AIDE_STATE_DIR="$STATE3" sh "$RS" "$ZIP" "$tmp/restore4"
check test -z "$(find "$OFFICE3" "$STATE3" -type f)"

# A tampered file must fail the sha256 check.
T=$tmp/tamper
mkdir -p "$T"
unzip -q "$ZIP" -d "$T"
printf 'changed\n' >> "$T/skills/aide-demo-skill/SKILL.md"
(cd "$T" && zip -q -X -r "$tmp/tampered.zip" .)
expect_status 1 sh "$RS" "$tmp/tampered.zip" "$tmp/restore5"

printf '\n%s checks, %s failed\n' "$checks" "$fails"
[ "$fails" -eq 0 ]
