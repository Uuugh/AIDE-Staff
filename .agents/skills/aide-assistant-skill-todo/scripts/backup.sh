#!/bin/sh
# backup.sh - copy the staff store (staff.db) to AIDE_BACKUP_DIR with the sqlite3 backup API.
# Keeps the last 10 copies. Refuses a folder inside a git repository.
# Shell: POSIX sh. Needs: python3, git (only for the check).
# Exit codes: 0 ok, 1 refused or runtime failure, 2 usage error.
set -eu

HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)

usage() {
	cat <<USAGE
Usage: backup.sh
  Copies \$AIDE_STATE_DIR/staff.db (default ~/.local/state/aide) to \$AIDE_BACKUP_DIR
  (default \$HOME/aide-office/backups) and keeps the last 10 copies. Prints the new file.
  The backup folder must not be inside a git repository.
Exit: 0 ok, 1 refused or runtime failure, 2 usage error.
USAGE
}

case ${1:-} in
	'') ;;
	-h | --help) usage; exit 0 ;;
	*) printf 'backup: takes no argument\nTry: backup.sh --help\n' >&2; exit 2 ;;
esac

state=${AIDE_STATE_DIR:-$HOME/.local/state/aide}
[ -f "$state/staff.db" ] || { printf 'backup: no store at %s/staff.db\n' "$state" >&2; exit 1; }
dest=${AIDE_BACKUP_DIR:-$HOME/aide-office/backups}
mkdir -p -- "$dest" || { printf 'backup: cannot create %s\n' "$dest" >&2; exit 1; }
if git -C "$dest" rev-parse --git-dir >/dev/null 2>&1; then
	printf 'backup: %s is inside a git repository; set AIDE_BACKUP_DIR to another folder\n' "$dest" >&2
	exit 1
fi
python3 -I "$HERE/staffdb.py" backup "$dest"
