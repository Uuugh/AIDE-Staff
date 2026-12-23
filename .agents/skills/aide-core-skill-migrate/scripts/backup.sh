#!/bin/sh
# backup.sh - ONE zip before any change: live DB (sqlite backup API), config, state, extra paths.
# Shell: POSIX sh. Needs: python3, zip, mktemp. Reads the live files; writes only the zip and a temp folder.
set -eu

usage() {
  cat <<'EOT'
Usage: backup.sh [--out ZIP] [PATH...]
Makes one zip of: the live OpenCode DB (consistent snapshot), ~/.config/opencode,
~/.local/state/aide and each extra PATH. Default ZIP: ~/projects/aide-before-merge-TIME.zip
(the host sees ~/projects). Keeps secrets exactly as they are and sets mode 600 on the zip.
Prints the zip path and its size. Never prints file content.
Exit: 0 ok, 1 failure, 2 usage error.
EOT
}
out=$HOME/projects/aide-before-merge-$(date +%Y%m%d-%H%M%S).zip
if [ "${1:-}" = --out ]; then [ $# -ge 2 ] || { usage >&2; exit 2; }; out=$2; shift 2; fi
case ${1:-} in -h|--help) usage; exit 0 ;; esac
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
db=$HOME/.local/share/opencode/opencode.db
if [ -f "$db" ]; then
  python3 -I -c '
import sqlite3, sys
s = sqlite3.connect("file:" + sys.argv[1] + "?mode=ro", uri=True)
d = sqlite3.connect(sys.argv[2]); s.backup(d); d.close(); s.close()' "$db" "$tmp/opencode.db"
fi
for p in "$HOME/.config/opencode" "$HOME/.local/state/aide" "$@"; do
  [ -e "$p" ] || continue
  # keep the full path inside the zip, without the leading slash
  mkdir -p "$tmp/files$(dirname -- "$p")"
  cp -a -- "$p" "$tmp/files$(dirname -- "$p")/" 2>/dev/null || printf 'WARNING: part of %s was unreadable and is NOT in the zip\n' "$p"
done
(cd "$tmp" && zip -qr "$out.new" .) || { printf 'backup.sh: zip failed\n' >&2; exit 1; }
mv -- "$out.new" "$out"; chmod 600 "$out"
printf '%s  %s\n' "$out" "$(du -h "$out" | cut -f1)"
