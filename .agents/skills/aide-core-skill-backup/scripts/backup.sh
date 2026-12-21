#!/bin/sh
# shellcheck disable=SC2154 # the aide_ variables come from paths.sh
# backup.sh - write one dated zip of the AIDE core state. It deletes and overwrites nothing.
# Contents: handoffs, a staff.db snapshot (never the live db), agent and skill files, config without secrets.
# Shell: POSIX sh. Needs: zip, python3, sha256sum, find, sed, sort, mktemp.
set -eu
# shellcheck source=/dev/null
. "$(dirname -- "$0")/../../aide-core/scripts/paths.sh"

umask 077
BACKUP_DIR=${AIDE_BACKUP_DIR:-$HOME/projects/backups}
STAFFDB=${AIDE_STAFFDB_PY:-$aide_root/.agents/skills/aide-assistant-skill-todo/scripts/staffdb.py}
TAB=$(printf '\t')
tmp='' partial='' st=0

usage() {
  cat <<'EOF'
Usage: backup.sh [--dry-run]
       backup.sh --help
Writes $AIDE_BACKUP_DIR/aide-backup-<UTC time>.zip (default $HOME/projects/backups).
Contents: handoffs, staff.db snapshot, agent and skill files, config without secrets.
--dry-run prints the planned files and the zip path. It writes nothing.
Exit: 0 ok, 1 runtime problem, 2 usage error.
EOF
}
die() { printf 'backup.sh: %s\n' "$*" >&2; exit 1; }
usage_error() { printf 'backup.sh: %s\n' "$*" >&2; usage >&2; exit 2; }

cleanup() {
  st=$?
  if [ -n "$partial" ]; then rm -f -- "$partial"; fi
  if [ -n "$tmp" ] && [ -d "$tmp" ]; then rm -rf -- "$tmp"; fi
  exit "$st"
}

# is_secret PATH: 0 when the file name looks like a secret or a key. Reason: never back up credentials.
is_secret() {
  lower=$(basename -- "$1" | tr '[:upper:]' '[:lower:]')
  case $lower in
    .env|.env.*|*.env|*key*|*token*|*secret*|*password*|*credential*|*.pem|*.p12|*.pfx|*.kdbx|id_*) return 0 ;;
    *) return 1 ;;
  esac
}

# list_files: print SRC<TAB>ZIP-PATH for each file in the backup set, except the db snapshot.
list_files() {
  for f in "$aide_state"/*handoff*.md; do
    [ -f "$f" ] && printf '%s\t%s\n' "$f" "handoffs/$(basename -- "$f")"
  done
  for f in "$aide_root"/.agents/agents/*.md; do
    [ -f "$f" ] || continue
    case $f in *-handoff.md) continue ;; esac
    printf '%s\t%s\n' "$f" "agents/$(basename -- "$f")"
  done
  if [ -d "$aide_root/.agents/skills" ]; then
    find "$aide_root/.agents/skills" -type f | LC_ALL=C sort | while IFS= read -r f; do
      is_secret "$f" && continue
      printf '%s\t%s\n' "$f" "skills/${f#"$aide_root"/.agents/skills/}"
    done
  fi
  [ -f "$aide_root/AGENTS.md" ] && printf '%s\t%s\n' "$aide_root/AGENTS.md" "config/AGENTS.md"
  find "$aide_root/.agents" -path "$aide_root/.agents/skills" -prune -o -type f \
    \( -name '*.conf' -o -name '*.toml' -o -name '*.json' -o -name '*.yaml' -o -name '*.yml' \) -print \
    | LC_ALL=C sort | while IFS= read -r f; do
      is_secret "$f" && continue
      printf '%s\t%s\n' "$f" "config/${f#"$aide_root"/.agents/}"
    done
  return 0
}

dry_run() {
  list_files | while IFS="$TAB" read -r src dst; do printf 'would add %s\n' "$dst"; done
  printf 'would add db/staff-<time>.db (staffdb.py backup, integrity checked)\n'
  printf 'would write %s\n' "$1"
}

run_backup() {
  out=$1
  [ -f "$STAFFDB" ] || die "staffdb.py not found: $STAFFDB"
  for c in zip python3 sha256sum; do
    command -v "$c" >/dev/null 2>&1 || die "$c is required"
  done
  [ ! -e "$out" ] || die "already exists: $out"
  mkdir -p -- "$BACKUP_DIR"
  tmp=$(mktemp -d) || die "mktemp failed"
  trap cleanup EXIT
  stage=$tmp/stage
  mkdir -p -- "$stage/db"

  list_files > "$tmp/list"
  count=0
  while IFS="$TAB" read -r src dst; do
    mkdir -p -- "$stage/$(dirname -- "$dst")"
    cp -- "$src" "$stage/$dst"
    count=$((count + 1))
  done < "$tmp/list"

  # The snapshot comes from the sqlite backup API, so the live db and its wal files are never copied.
  snap=$(python3 -I "$STAFFDB" backup "$tmp/dbsnap") || die "staff.db snapshot failed"
  [ -f "$snap" ] || die "staff.db snapshot missing: $snap"
  check=$(python3 -I -c 'import sqlite3, sys; print(sqlite3.connect(sys.argv[1]).execute("pragma integrity_check").fetchone()[0])' "$snap") \
    || die "snapshot is not a readable database"
  [ "$check" = ok ] || die "snapshot integrity check failed: $check"
  cp -- "$snap" "$stage/db/$(basename -- "$snap")"
  count=$((count + 1))

  # The manifest lists every file in the zip with its sha256. Reason: restore can prove each file is intact.
  (cd -- "$stage" && find . -type f | sed 's|^\./||' | LC_ALL=C sort) > "$tmp/files" || die "cannot list the staging folder"
  : > "$stage/MANIFEST.sha256"
  while IFS= read -r rel; do
    (cd -- "$stage" && sha256sum -- "$rel") >> "$stage/MANIFEST.sha256"
  done < "$tmp/files"

  partial=$out.partial
  (cd -- "$stage" && zip -q -X -r "$partial" .) || die "zip failed"
  mv -- "$partial" "$out"
  partial=''
  printf '%s\n' "$out"
  printf 'files: %s (plus MANIFEST.sha256)\n' "$count" >&2
}

main() {
  dry=0
  while [ $# -gt 0 ]; do
    case $1 in
      --dry-run) dry=1 ;;
      --help|-h) usage; exit 0 ;;
      --) shift; [ $# -eq 0 ] || usage_error "unexpected argument: $1"; break ;;
      -*) usage_error "unknown option: $1" ;;
      *) usage_error "unexpected argument: $1" ;;
    esac
    shift
  done
  stamp=$(date -u +%Y%m%dT%H%M%SZ)
  out=$BACKUP_DIR/aide-backup-$stamp.zip
  if [ "$dry" -eq 1 ]; then
    dry_run "$out"
  else
    run_backup "$out"
  fi
}

main "$@"
