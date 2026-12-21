#!/bin/sh
# restore-full.sh - put AIDE back in place from an aide-full archive (pack.sh), in one run.
# It restores the office core, staff.db, opencode.db, SSH keys, OpenCode config and provider/MCP state,
# and overwrites what is there. Files that are identical are skipped.
# Shell: POSIX sh. Needs: tar, sha256sum, cmp, python3, sh; gpg for an encrypted archive.
set -eu
here=$(cd -- "$(dirname -- "$0")" && pwd)
BACKUP_DIR=${AIDE_BACKUP_DIR:-$HOME/projects/backups}
HOME_ROOT=${AIDE_RESTORE_HOME:-$HOME}
STATE_DIR=${AIDE_STATE_DIR:-$HOME/.local/state/aide}
TAB=$(printf '\t')

usage() {
  cat <<'EOF'
Usage: restore-full.sh [--apply] [ARCHIVE]
       restore-full.sh --help
ARCHIVE: an aide-full-<time>.tar.gz.gpg or .tar.gz from pack.sh. Default: the newest one in $AIDE_BACKUP_DIR.
Default: prints the plan and changes nothing.
--apply: restores everything. Existing files are overwritten, identical files are left alone.
  It stops if OpenCode or the staff tool still has a database open.
Test only: AIDE_GPG_PASSFILE=PATH reads the passphrase from a file instead of the prompt.
Exit: 0 ok, 1 runtime problem or refused, 2 usage error.
EOF
}
die() { printf 'restore-full.sh: %s\n' "$*" >&2; exit 1; }

apply=0 archive=''
while [ $# -gt 0 ]; do
  case $1 in
    --apply) apply=1 ;;
    --help|-h) usage; exit 0 ;;
    -*) printf 'restore-full.sh: unknown option: %s\n' "$1" >&2; usage >&2; exit 2 ;;
    *) [ -z "$archive" ] || { printf 'restore-full.sh: one archive only\n' >&2; exit 2; }; archive=$1 ;;
  esac
  shift
done

if [ -z "$archive" ]; then
  # The newest archive in the backup folder (names sort by time).
  for f in "$BACKUP_DIR"/aide-full-*.tar.gz*; do
    case $f in *.sha256) continue ;; esac
    [ -f "$f" ] && archive=$f
  done
  [ -n "$archive" ] || die "no archive in $BACKUP_DIR; give the path"
fi
[ -f "$archive" ] || die "archive not found: $archive"
for c in tar sha256sum cmp python3; do command -v "$c" >/dev/null 2>&1 || die "$c is required"; done

umask 077
tmp=$(mktemp -d) || die "mktemp failed"
trap 'rm -rf -- "$tmp"' EXIT
dest=$tmp/staging
mkdir -p -- "$dest"

# 1. Outer checksum, when the .sha256 sits next to the archive.
if [ -f "$archive.sha256" ]; then
  (cd -- "$(dirname -- "$archive")" && sha256sum -c -- "$(basename -- "$archive.sha256")") >/dev/null \
    || die "sha256 of the archive does not match: the copy is damaged or changed"
  printf 'archive sha256 ok\n'
fi

# 2. Decrypt if needed (gpg asks for the passphrase), then unpack into the private staging folder.
case $archive in
  *.gpg)
    if [ -n "${AIDE_GPG_PASSFILE:-}" ]; then
      gpg --batch --yes --pinentry-mode loopback --passphrase-file "$AIDE_GPG_PASSFILE" --decrypt -o "$tmp/full.tar.gz" -- "$archive" \
        || die "decryption failed: wrong passphrase or damaged archive"
    else
      gpg --decrypt -o "$tmp/full.tar.gz" -- "$archive" || die "decryption failed: wrong passphrase or damaged archive"
    fi
    ;;
  *) cp -- "$archive" "$tmp/full.tar.gz" ;;
esac
tar -xzf "$tmp/full.tar.gz" -C "$dest" || die "unpack failed"

# 3. Every file must match MANIFEST.sha256, and no file may be missing from it.
[ -f "$dest/MANIFEST.sha256" ] || die "no MANIFEST.sha256 in the archive"
(cd -- "$dest" && sha256sum -c --quiet MANIFEST.sha256) || die "a file in the archive does not match its sha256"
(cd -- "$dest" && find . -type f ! -name MANIFEST.sha256 | sed 's|^\./||' | LC_ALL=C sort) > "$tmp/found"
(cd -- "$dest" && sed 's/^[0-9a-f]*  //' MANIFEST.sha256 | LC_ALL=C sort) > "$tmp/listed"
cmp -s "$tmp/found" "$tmp/listed" || die "files in the archive and MANIFEST.sha256 differ"
printf 'sha256 ok: %s files\n' "$(wc -l < "$tmp/listed" | tr -d ' ')"

# 4. Databases. A database is refused while a writer has it open (BEGIN IMMEDIATE fails).
db_free() { # db_free FILE: 1 only when another process holds a write lock on FILE; 0 otherwise (also when absent)
  [ -e "$1" ] || return 0
  if python3 -I -c 'import sqlite3, sys
c = sqlite3.connect(sys.argv[1], timeout=0)
try:
    c.execute("BEGIN IMMEDIATE"); c.execute("ROLLBACK")
except sqlite3.OperationalError as e:
    sys.exit(1 if "locked" in str(e) else 0)
except sqlite3.DatabaseError:
    sys.exit(0)' "$1"; then
    return 0
  fi
  return 1
}

# 5. Plan and apply.
if [ "$apply" -eq 1 ]; then
  # Refuse before changing anything if a database is busy.
  opencode_target=$HOME_ROOT/.local/share/opencode/opencode.db
  staff_target=$HOME_ROOT/.local/state/aide/staff.db
  db_free "$opencode_target" || die "OpenCode still has $opencode_target open: stop OpenCode, then run this again"
  db_free "$staff_target" || die "the staff database is in use: stop the staff tools, then run this again"
fi

printf 'plan:\n'
while IFS="$TAB" read -r kind name target; do
  case $kind in
    home)
      dst=$HOME_ROOT/$target
      if [ -e "$dst" ]; then printf '  replace   %s\n' "$dst"; else printf '  create    %s\n' "$dst"; fi ;;
    db) printf '  database  %s\n' "$HOME_ROOT/$target" ;;
  esac
done < "$dest/restore-map.tsv"
printf '  office    %s (restore.sh --replace)\n' "$STATE_DIR and the AIDE office folder"

if [ "$apply" -eq 0 ]; then
  printf 'dry run: nothing restored. Run with --apply to restore everything above.\n'
  exit 0
fi

# Home items: SSH, OpenCode config, provider and MCP state. Each target is replaced by the archive's copy.
while IFS="$TAB" read -r kind name target; do
  [ "$kind" = home ] || continue
  src=$dest/$name
  dst=$HOME_ROOT/$target
  if [ -d "$src" ]; then
    rm -rf -- "$dst"
    mkdir -p -- "$(dirname -- "$dst")"
    cp -a -- "$src" "$dst"
  else
    mkdir -p -- "$(dirname -- "$dst")"
    cp -a -- "$src" "$dst"
  fi
  printf 'restored %s\n' "$dst"
done < "$dest/restore-map.tsv"
[ -d "$HOME_ROOT/.ssh" ] && chmod 700 "$HOME_ROOT/.ssh"
if [ -d "$HOME_ROOT/.ssh" ]; then find "$HOME_ROOT/.ssh" -type f -exec chmod 600 {} +; fi

# Databases: replace the file and its wal and shm files, then copy the snapshot.
restore_db() { # restore_db SNAPSHOT TARGET
  mkdir -p -- "$(dirname -- "$2")"
  rm -f -- "$2-wal" "$2-shm"
  cp -- "$1" "$2"
  printf 'restored %s\n' "$2"
}
set -- "$dest"/db/staff-*.db
[ -f "$1" ] || die "no staff snapshot in the archive"
restore_db "$1" "$staff_target"
set -- "$dest"/db/opencode-*.db
[ -f "$1" ] || die "no opencode snapshot in the archive"
restore_db "$1" "$opencode_target"

# Office core: the archive's restore.sh, which overwrites differing files and skips identical ones.
sh "$here/restore.sh" --apply --replace "$dest/office/aide-backup.zip" "$tmp/office-unpack" \
  || die "office restore failed (restore.sh)"
printf 'done.\n'
