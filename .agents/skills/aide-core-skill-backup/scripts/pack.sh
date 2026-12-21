#!/bin/sh
# pack.sh - write one encrypted tarball that brings AIDE back online on a new host.
# Contents: the office core zip (restore.sh), staff.db and opencode.db snapshots (sqlite backup API,
# never a live copy), SSH keys, OpenCode config and provider/MCP state, Claude credentials,
# RESTORE.md (the handoff), and MANIFEST.sha256 for every file. The tar is encrypted with gpg
# (symmetric, AES256): you type the passphrase; nothing secret is stored unencrypted on disk.
# Writes: $AIDE_BACKUP_DIR/aide-full-<UTC>.tar.gz.gpg and a .sha256 next to it.
# Shell: POSIX sh. Needs: gpg, tar, python3, sha256sum, unzip not needed, sh.
set -eu
here=$(cd -- "$(dirname -- "$0")" && pwd)
# shellcheck source=/dev/null
. "$here/../../aide-core/scripts/paths.sh"

umask 077
BACKUP_DIR=${AIDE_BACKUP_DIR:-$HOME/projects/backups}
STAFFDB=${AIDE_STAFFDB_PY:-$aide_root/.agents/skills/aide-assistant-skill-todo/scripts/staffdb.py}
OPENCODE_DB=${AIDE_OPENCODE_DB:-$HOME/.local/share/opencode/opencode.db}
tmp='' partial=''

usage() {
  cat <<'EOF'
Usage: pack.sh [--dry-run] [--plain]
       pack.sh --help
Writes $AIDE_BACKUP_DIR/aide-full-<UTC time>.tar.gz.gpg (default $HOME/projects/backups) and its .sha256.
You are asked for the passphrase by gpg. Keep it out of chat and out of files.
--dry-run prints what would be packed and writes nothing.
Test only: AIDE_GPG_PASSFILE=PATH reads the passphrase from a file instead of the prompt.
Exit: 0 ok, 1 runtime problem, 2 usage error.
EOF
}
die() { printf 'pack.sh: %s\n' "$*" >&2; exit 1; }
cleanup() {
  if [ -n "$partial" ]; then rm -f -- "$partial"; fi
  if [ -n "$tmp" ] && [ -d "$tmp" ]; then rm -rf -- "$tmp"; fi
}
trap cleanup EXIT

dry=0 plain=0
while [ $# -gt 0 ]; do
  case $1 in
    --dry-run) dry=1 ;;
    --plain) plain=1 ;;
    --help|-h) usage; exit 0 ;;
    *) printf 'pack.sh: unexpected argument: %s\n' "$1" >&2; usage >&2; exit 2 ;;
  esac
  shift
done

for c in gpg tar python3 sha256sum; do command -v "$c" >/dev/null 2>&1 || die "$c is required"; done
[ -f "$STAFFDB" ] || die "staffdb.py not found: $STAFFDB"
[ -f "$OPENCODE_DB" ] || die "opencode.db not found: $OPENCODE_DB"
[ -f "$here/../RESTORE.md" ] || die "RESTORE.md not found next to the skill"

stamp=$(date -u +%Y%m%dT%H%M%SZ)
if [ "$plain" -eq 1 ]; then
  out=$BACKUP_DIR/aide-full-$stamp.tar.gz
  printf 'pack.sh: --plain writes the archive UNENCRYPTED. It holds SSH keys and provider logins in clear text.\n' >&2
else
  out=$BACKUP_DIR/aide-full-$stamp.tar.gz.gpg
fi

# home_items: print KIND<TAB>SOURCE<TAB>STAGE-NAME<TAB>HOME-RELATIVE-TARGET for each secret or config item that exists.
home_items() {
  printf 'home\t%s\tsecrets/ssh\t.ssh\n' "$HOME/.ssh"
  printf 'home\t%s\tsecrets/opencode-config\t.config/opencode\n' "$HOME/.config/opencode"
  printf 'home\t%s\tsecrets/opencode-quota-state\t.local/state/opencode/opencode-quota\n' "$HOME/.local/state/opencode/opencode-quota"
  printf 'home\t%s\tsecrets/claude-credentials.json\t.claude/.credentials.json\n' "$HOME/.claude/.credentials.json"
}

if [ "$dry" -eq 1 ]; then
  printf 'would write %s\n' "$out"
  printf 'would add office/aide-backup.zip (backup.sh, core state)\n'
  printf 'would add db/staff-<time>.db and db/opencode-<time>.db (integrity checked)\n'
  home_items | while IFS="$(printf '\t')" read -r kind src name target; do
    if [ -e "$src" ]; then printf 'would add %s (from %s -> home/%s)\n' "$name" "$src" "$target"
    else printf 'skip %s: not found (%s)\n' "$name" "$src"; fi
  done
  printf 'would add RESTORE.md and MANIFEST.sha256\n'
  exit 0
fi

[ ! -e "$out" ] || die "already exists: $out"
mkdir -p -- "$BACKUP_DIR"
tmp=$(mktemp -d) || die "mktemp failed"
stage=$tmp/stage
mkdir -p -- "$stage/office" "$stage/db" "$stage/secrets"
: > "$stage/restore-map.tsv"

# 1. Office core state: the existing zip backup, kept as one zip so restore.sh can check its manifest.
mkdir -p -- "$tmp/zipdir"
AIDE_BACKUP_DIR=$tmp/zipdir sh "$here/backup.sh" >/dev/null 2>&1 || die "core backup (backup.sh) failed"
set -- "$tmp"/zipdir/aide-backup-*.zip
[ -f "$1" ] || die "core backup zip not written"
cp -- "$1" "$stage/office/aide-backup.zip"

# 2. Databases: sqlite backup API snapshots, integrity checked. Live files and wal files are never copied.
snap=$(python3 -I "$STAFFDB" backup "$tmp/staffsnap") || die "staff.db snapshot failed"
[ -f "$snap" ] || die "staff.db snapshot missing"
check=$(python3 -I -c 'import sqlite3, sys; print(sqlite3.connect(sys.argv[1]).execute("pragma integrity_check").fetchone()[0])' "$snap") \
  || die "staff.db snapshot is not a readable database"
[ "$check" = ok ] || die "staff.db snapshot integrity check failed: $check"
cp -- "$snap" "$stage/db/staff-$stamp.db"
printf 'db\tdb/staff-%s.db\t.local/state/aide/staff.db\n' "$stamp" >> "$stage/restore-map.tsv"

python3 -I - "$OPENCODE_DB" "$stage/db/opencode-$stamp.db" <<'PY' || die "opencode.db snapshot failed"
import sqlite3, sys
src = sqlite3.connect("file:" + sys.argv[1] + "?mode=ro", uri=True)
dst = sqlite3.connect(sys.argv[2])
src.backup(dst)
check = dst.execute("pragma integrity_check").fetchone()[0]
dst.close(); src.close()
if check != "ok":
    sys.exit("integrity check failed: " + check)
PY
printf 'db\tdb/opencode-%s.db\t.local/share/opencode/opencode.db\n' "$stamp" >> "$stage/restore-map.tsv"

# 3. Secrets and config from the home folder (SSH keys, provider logins, MCP settings). Missing items are skipped and listed.
home_items | while IFS="$(printf '\t')" read -r kind src name target; do
  if [ -e "$src" ]; then
    mkdir -p -- "$(dirname -- "$stage/$name")"
    cp -a -- "$src" "$stage/$name"
    printf '%s\t%s\t%s\n' "$kind" "$name" "$target" >> "$stage/restore-map.tsv"
  else
    printf 'pack.sh: skipped (not found): %s\n' "$src" >&2
  fi
done

# 4. The handoff travels inside the archive. Then every file gets a sha256 line.
cp -- "$here/../RESTORE.md" "$stage/RESTORE.md"
(cd -- "$stage" && find . -type f ! -name MANIFEST.sha256 | sed 's|^\./||' | LC_ALL=C sort > "$tmp/files") \
  || die "cannot list the staging folder"
(cd -- "$stage" && while IFS= read -r rel; do sha256sum -- "$rel"; done < "$tmp/files" > MANIFEST.sha256) \
  || die "cannot write MANIFEST.sha256"
count=$(wc -l < "$tmp/files" | tr -d ' ')

# 5. One tarball, then encrypt it. The plain tar stays in the private temp folder and is deleted on exit.
tar -C "$stage" -czf "$tmp/full.tar.gz" . || die "tar failed"
partial=$out.partial
if [ "$plain" -eq 1 ]; then
  cp -- "$tmp/full.tar.gz" "$partial" || die "copy failed"
elif [ -n "${AIDE_GPG_PASSFILE:-}" ]; then
  gpg --batch --yes --pinentry-mode loopback --passphrase-file "$AIDE_GPG_PASSFILE" \
    --symmetric --cipher-algo AES256 -o "$partial" "$tmp/full.tar.gz" || die "gpg failed"
else
  gpg --symmetric --cipher-algo AES256 -o "$partial" "$tmp/full.tar.gz" || die "gpg failed (it needs a terminal for the passphrase)"
fi
mv -- "$partial" "$out"
partial=''
(cd -- "$BACKUP_DIR" && sha256sum -- "$(basename -- "$out")" > "$(basename -- "$out").sha256") || die "cannot write the .sha256"
printf '%s\n' "$out"
printf 'files: %s (plus MANIFEST.sha256 inside the archive); checksum: %s.sha256\n' "$count" "$out" >&2
