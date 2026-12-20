#!/bin/sh
# inventory.sh - list what the merge staging holds, and compare a folder with the live one.
# Shell: POSIX sh. Needs: find, du, sha256sum, sort, cp. Reads only; copies only with --copy-unique.
set -eu

usage() {
  cat <<'EOT'
Usage:
  inventory.sh list [STAGING]
  inventory.sh compare OLD_DIR LIVE_DIR [--copy-unique]
list     one line per kind in STAGING/old: files and size. Default STAGING: ~/.local/state/aide/merge-staging
compare  classify each file of OLD_DIR by relative path against LIVE_DIR:
         identical (same sha256), unique (not in LIVE_DIR), conflict (differs).
         Prints the counts, then the unique and conflict paths. Never prints file content.
         --copy-unique copies the unique files with cp -an (never overwrites; keeps the mode).
Exit: 0 ok, 2 usage error.
EOT
}
usage_error() { printf 'inventory.sh: %s\n' "$*" >&2; usage >&2; exit 2; }

cmd=${1:-}
[ -n "$cmd" ] || usage_error "a command is required"
shift
case $cmd in
  list)
    st=${1:-$HOME/.local/state/aide/merge-staging}
    [ -d "$st/old" ] || { printf 'inventory.sh: no %s/old\n' "$st" >&2; exit 1; }
    for d in "$st"/old/*/; do
      [ -d "$d" ] || continue
      n=$(find "$d" -type f | wc -l | tr -d ' ')
      sz=$(du -sh "$d" 2>/dev/null | cut -f1)
      printf '%-14s %6s files %8s\n' "$(basename "$d")" "$n" "$sz"
    done
    ;;
  compare)
    [ $# -ge 2 ] || usage_error "compare needs OLD_DIR and LIVE_DIR"
    old=${1%/}; live=${2%/}; copy=0
    [ "${3:-}" = --copy-unique ] && copy=1
    [ -d "$old" ] || usage_error "not a folder: $old"
    i=0; u=0; c=0; ulist=''; clist=''
    nl='
'
    list=$(cd "$old" && find . -type f | sort)
    for f in $list; do
      f=${f#./}
      if [ ! -e "$live/$f" ]; then
        u=$((u + 1)); ulist="$ulist$f$nl"
        if [ "$copy" = 1 ]; then mkdir -p "$(dirname "$live/$f")"; cp -an "$old/$f" "$live/$f"; fi
      elif [ "$(sha256sum < "$old/$f")" = "$(sha256sum < "$live/$f")" ]; then
        i=$((i + 1))
      else
        c=$((c + 1)); clist="$clist$f$nl"
      fi
    done
    printf 'identical %d  unique %d  conflict %d\n' "$i" "$u" "$c"
    [ -z "$ulist" ] || printf 'UNIQUE%s:\n%s' "$([ "$copy" = 1 ] && echo ' (copied)')" "$ulist"
    [ -z "$clist" ] || printf 'CONFLICT:\n%s' "$clist"
    ;;
  -h|--help) usage ;;
  *) usage_error "unknown command: $cmd" ;;
esac
