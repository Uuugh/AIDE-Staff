#!/bin/sh
# restore-full.sh - unpack an aide-full tarball from pack.sh into a NEW folder, check every hash,
# then show the plan. --apply copies files into the home folder and never overwrites.
# Shell: POSIX sh. Needs: gpg, tar, sha256sum, python3, sh.
set -eu
here=$(cd -- "$(dirname -- "$0")" && pwd)

usage() {
  cat <<'EOF'
Usage: restore-full.sh [--apply] ARCHIVE DEST
       restore-full.sh --help
ARCHIVE: aide-full-<time>.tar.gz.gpg from pack.sh. DEST: a new or empty folder (staging, not the install).
Default: check and print the plan. Nothing in the home folder changes.
--apply: copy the home items (SSH, OpenCode config, provider and MCP state, Claude credentials) into
  $AIDE_RESTORE_HOME (default $HOME), and the office core zip through restore.sh --apply.
  It refuses if any target exists. Databases are never copied by this script: see RESTORE.md.
Test only: AIDE_GPG_PASSFILE=PATH reads the passphrase from a file instead of the prompt.
Exit: 0 ok, 1 runtime problem or refused, 2 usage error.
EOF
}
die() { printf 'restore-full.sh: %s\n' "$*" >&2; exit 1; }
usage_error() { printf 'restore-full.sh: %s\n' "$*" >&2; usage >&2; exit 2; }

apply=0
while [ $# -gt 0 ]; do
  case $1 in
    --apply) apply=1 ;;
    --help|-h) usage; exit 0 ;;
    -*) usage_error "unknown option: $1" ;;
    *) break ;;
  esac
  shift
done
[ $# -eq 2 ] || usage_error "need ARCHIVE and DEST"
archive=$1 dest=$2
[ -f "$archive" ] || die "archive not found: $archive"
for c in gpg tar sha256sum; do command -v "$c" >/dev/null 2>&1 || die "$c is required"; done

# 1. The outer checksum, if the .sha256 sits next to the archive.
if [ -f "$archive.sha256" ]; then
  (cd -- "$(dirname -- "$archive")" && sha256sum -c -- "$(basename -- "$archive.sha256")") >/dev/null \
    || die "sha256 of the archive does not match $archive.sha256: the copy is damaged or changed"
  printf 'archive sha256 ok\n'
else
  printf 'no .sha256 next to the archive: skipping the outer check\n' >&2
fi

umask 077
tmp=$(mktemp -d) || die "mktemp failed"
trap 'rm -rf -- "$tmp"' EXIT
source_sum=$(sha256sum -- "$archive" | cut -d' ' -f1)

# 2. DEST must be new or empty, or a staging folder that this same archive made (the dry run then --apply).
if [ -e "$dest" ] && [ -n "$(ls -A -- "$dest")" ]; then
  made_from=''
  if [ -f "$dest/.source-sha256" ]; then made_from=$(cat -- "$dest/.source-sha256"); fi
  if [ "$made_from" != "$source_sum" ]; then die "DEST is not empty and was not made from this archive: $dest"; fi
  printf 'reusing the staging folder from this archive: %s\n' "$dest" >&2
else
  mkdir -p -- "$dest"
  # 3. Decrypt (asks for the passphrase), then unpack.
  if [ -n "${AIDE_GPG_PASSFILE:-}" ]; then
    gpg --batch --yes --pinentry-mode loopback --passphrase-file "$AIDE_GPG_PASSFILE" \
      --decrypt -o "$tmp/full.tar.gz" -- "$archive" || die "decryption failed: wrong passphrase or damaged archive"
  else
    gpg --decrypt -o "$tmp/full.tar.gz" -- "$archive" || die "decryption failed: wrong passphrase or damaged archive"
  fi
  tar -xzf "$tmp/full.tar.gz" -C "$dest" || die "unpack failed"
  printf '%s\n' "$source_sum" > "$dest/.source-sha256"
fi

# 4. Every file inside must match MANIFEST.sha256, and no file may be missing from it.
[ -f "$dest/MANIFEST.sha256" ] || die "no MANIFEST.sha256 in the archive"
(cd -- "$dest" && sha256sum -c --quiet MANIFEST.sha256) || die "a file in the archive does not match its sha256"
(cd -- "$dest" && find . -type f ! -name MANIFEST.sha256 ! -name .source-sha256 | sed 's|^\./||' | LC_ALL=C sort) > "$tmp/found"
(cd -- "$dest" && sed 's/^[0-9a-f]*  //' MANIFEST.sha256 | LC_ALL=C sort) > "$tmp/listed"
cmp -s "$tmp/found" "$tmp/listed" || die "files in the archive and MANIFEST.sha256 differ"
printf 'sha256 ok: %s files in %s\n' "$(wc -l < "$tmp/listed" | tr -d ' ')" "$dest"

# 5. Plan. Target home is AIDE_RESTORE_HOME, so a test or a new host can use a folder other than $HOME.
home_root=${AIDE_RESTORE_HOME:-$HOME}
conflicts=0
while IFS="$(printf '\t')" read -r kind name target; do
  case $kind in
    home)
      if [ -e "$home_root/$target" ]; then printf 'exists  %s (refused with --apply)\n' "$home_root/$target"; conflicts=$((conflicts + 1))
      else printf 'copy    %s -> %s\n' "$dest/$name" "$home_root/$target"; fi ;;
    db)
      printf 'manual  %s: stop opencode and the staff writers first, then copy %s to %s\n' "$target" "$dest/$name" "$home_root/$target" ;;
  esac
done < "$dest/restore-map.tsv"
printf 'office  %s: restored through restore.sh\n' "$dest/office/aide-backup.zip"

if [ "$apply" -eq 0 ]; then
  printf 'dry run: nothing restored. Add --apply to copy the items above.\n'
  [ "$conflicts" -eq 0 ] || exit 1
  exit 0
fi

# 6. Apply: refuse before copying anything if a target exists.
[ "$conflicts" -eq 0 ] || die "$conflicts target(s) already exist; nothing copied"
while IFS="$(printf '\t')" read -r kind name target; do
  [ "$kind" = home ] || continue
  mkdir -p -- "$(dirname -- "$home_root/$target")"
  cp -a -- "$dest/$name" "$home_root/$target"
  printf 'copied %s\n' "$home_root/$target"
done < "$dest/restore-map.tsv"
[ -d "$home_root/.ssh" ] && chmod 700 "$home_root/.ssh"
find "$home_root/.ssh" -type f -exec chmod 600 {} + 2>/dev/null || true

sh "$here/restore.sh" --apply "$dest/office/aide-backup.zip" "$tmp/office-unpack" \
  || die "office restore failed (restore.sh)"
printf 'done. Databases and the next checks are in RESTORE.md.\n'
