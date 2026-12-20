#!/bin/sh
# swap-db.sh - swap the OpenCode DB for the merged copy. Run ON THE HOST, as the user.
# Shell: POSIX sh. Needs: docker, sudo (only if the DB folder is not yours), date, cp, mv, rm.
#   sh swap-db.sh --dry-run [container]   shows what it would do, changes nothing
#   sh swap-db.sh [container]             does it
# Env: MERGED    path of the merged copy, a container or a host path (default: the merge-staging folder)
#      MIN       sessions the live DB must have afterwards (default: the count of the merged copy)
#      SESSIONS  sessions.py path inside the container (default: the staff folder copy)
# Finds the container and the host folders itself. Keeps the old DB as opencode.db.bak-TIME.
# A failure after the container is stopped puts the old DB back and starts the container again.
set -eu
DRY=0; NAME=''
for a in "$@"; do case $a in --dry-run) DRY=1 ;; *) NAME=$a ;; esac; done
say() { printf '%s\n' "$*"; }
die() { say "STOP: $*"; exit 1; }
run() { if [ "$DRY" = 1 ]; then say "  would run: $*"; else "$@"; fi; }
priv() { if [ "$DRY" = 1 ]; then say "  would run: $*"; elif "$@" 2>/dev/null; then :; else sudo "$@"; fi; }

command -v docker >/dev/null || die "docker not found"
if [ -z "$NAME" ]; then
  list=$(docker ps --format '{{.Names}} {{.Image}}' | grep -i aide | grep -viE 'sandbox|watchtower|llama|whisper' | awk '{print $1}' || true)
  count=$(printf '%s' "$list" | grep -c . || true)
  [ "$count" -eq 1 ] || die "found $count candidate containers (${list:-none}). Run again with the name"
  NAME=$list
fi
docker inspect "$NAME" >/dev/null 2>&1 || die "no container named $NAME"
mnt() { docker inspect -f "{{range .Mounts}}{{if eq .Destination \"$1\"}}{{.Source}}{{end}}{{end}}" "$NAME"; }
LOCAL=$(mnt /home/aide/.local); PROJ=$(mnt /home/aide/projects); HOMEM=$(mnt /home/aide)
[ -n "$LOCAL" ] || { [ -z "$HOMEM" ] || LOCAL=$HOMEM/.local; }
[ -n "$PROJ" ] || { [ -z "$HOMEM" ] || PROJ=$HOMEM/projects; }
if [ -z "$LOCAL" ] || [ -z "$PROJ" ]; then die "could not find the host folders for /home/aide/.local and /home/aide/projects"; fi
# a container path under /home/aide is mapped to its host folder
hostpath() {
  case $1 in
    /home/aide/.local/*) printf '%s\n' "$LOCAL/${1#/home/aide/.local/}" ;;
    /home/aide/projects/*) printf '%s\n' "$PROJ/${1#/home/aide/projects/}" ;;
    /home/aide/*) if [ -n "$HOMEM" ]; then printf '%s\n' "$HOMEM/${1#/home/aide/}"; else printf '%s\n' "$1"; fi ;;
    *) printf '%s\n' "$1" ;;
  esac
}
: "${SESSIONS:=/home/aide/staff/.agents/skills/aide-core-skill-migrate/scripts/sessions.py}"
CSRC=${MERGED:-/home/aide/.local/state/aide/merge-staging/merged.db}
DB=$LOCAL/share/opencode/opencode.db; SRC=$(hostpath "$CSRC")
say "container : $NAME"; say "live DB   : $DB"; say "new DB    : $SRC"

say "1/6 checking the merged DB"
if ! test -f "$SRC" && ! sudo test -f "$SRC"; then die "$SRC not found"; fi
if [ -z "${MIN:-}" ]; then
  MIN=$(docker exec -u aide "$NAME" python3 -I -c "import sqlite3,sys; print(sqlite3.connect('file:'+sys.argv[1]+'?mode=ro',uri=True).execute('select count(*) from session_v2').fetchone()[0])" "$CSRC" 2>/dev/null || echo 1)
fi
say "expected sessions: at least $MIN"

TS=$(date +%Y%m%d-%H%M%S); BAK=$DB.bak-$TS
rollback() {
  say "FAILED - putting the old DB back"
  docker stop "$NAME" >/dev/null 2>&1 || true
  if [ -e "$BAK" ]; then priv rm -f "$DB" "$DB-wal" "$DB-shm"; priv mv "$BAK" "$DB"; fi
  docker start "$NAME" >/dev/null 2>&1 || true
  say "Old DB restored and container started."
}
# errexit is off inside "if swap", so each step ends with || return 1
swap() {
  say "2/6 stopping $NAME"; run docker stop "$NAME" || return 1
  say "3/6 keeping the old DB as $BAK"; priv mv "$DB" "$BAK" || return 1; priv rm -f "$DB-wal" "$DB-shm" || return 1
  say "4/6 installing the new DB"; priv cp "$SRC" "$DB" || return 1; priv chmod 600 "$DB" || return 1
  priv chown --reference="$BAK" "$DB" || return 1
  say "5/6 starting $NAME"; run docker start "$NAME" || return 1
  say "6/6 checking"
}
if [ "$DRY" = 1 ]; then swap; say "DRY RUN done. Nothing changed."; exit 0; fi
if swap; then
  n=0
  for _ in $(seq 1 30); do
    n=$(docker exec -u aide "$NAME" python3 -I "$SESSIONS" count 2>/dev/null || echo 0)
    [ "${n:-0}" -ge "$MIN" ] && break
    sleep 2
  done
  [ "${n:-0}" -ge "$MIN" ] || { rollback; exit 1; }
else
  rollback; exit 1
fi
say "OK: $NAME is running with $n sessions. Old DB kept at $BAK"
say "Undo any time: docker stop $NAME; rm -f $DB*; mv $BAK $DB; docker start $NAME"
