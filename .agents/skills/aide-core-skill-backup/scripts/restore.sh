#!/bin/sh
# shellcheck disable=SC2154 # the aide_ variables come from paths.sh
# restore.sh - unpack a backup zip into a new folder, check every sha256, then show or apply the plan.
# Default: prints the plan and changes no live file. --apply copies files, and only where no file exists.
# Shell: POSIX sh. Needs: unzip, sha256sum, find, sed, sort, comm, mktemp.
set -eu
# shellcheck source=/dev/null
. "$(dirname -- "$0")/../../aide-core/scripts/paths.sh"

umask 077
TAB=$(printf '\t')
tmp=''

usage() {
  cat <<'EOF'
Usage: restore.sh [--apply] ZIP DEST
       restore.sh --help
Unpacks ZIP into DEST, which must be new or empty. Checks each sha256 in MANIFEST.sha256.
Default: prints the restore plan only. --apply copies files to their targets and refuses if any target exists.
Targets: handoffs to $AIDE_STATE_DIR; agents, skills and config to the office folder.
The staff database is never restored. Stop the writers, then copy db/ by hand.
Exit: 0 ok, 1 runtime problem or refused, 2 usage error.
EOF
}
die() { printf 'restore.sh: %s\n' "$*" >&2; exit 1; }
usage_error() { printf 'restore.sh: %s\n' "$*" >&2; usage >&2; exit 2; }

cleanup() {
  st=$?
  if [ -n "$tmp" ] && [ -d "$tmp" ]; then rm -rf -- "$tmp"; fi
  exit "$st"
}

# safe_path REL: 0 when REL is a relative path with no .. part and no leading slash. Reason: block path escape.
safe_path() {
  case $1 in
    ''|/*|..|../*|*/..|*/../*) return 1 ;;
    *) return 0 ;;
  esac
}

# target_of REL: print the live path for a zip path, or nothing for db/ and unknown folders.
target_of() {
  case $1 in
    handoffs/*) printf '%s/%s\n' "$aide_state" "${1#handoffs/}" ;;
    agents/*) printf '%s/.agents/agents/%s\n' "$aide_root" "${1#agents/}" ;;
    skills/*) printf '%s/.agents/skills/%s\n' "$aide_root" "${1#skills/}" ;;
    config/AGENTS.md) printf '%s/AGENTS.md\n' "$aide_root" ;;
    config/*) printf '%s/.agents/%s\n' "$aide_root" "${1#config/}" ;;
    *) return 1 ;;
  esac
}

main() {
  apply=0 replace=0
  while [ $# -gt 0 ]; do
    case $1 in
      --apply) apply=1 ;;
      --replace) replace=1 ;;
      --help|-h) usage; exit 0 ;;
      --) shift; break ;;
      -*) usage_error "unknown option: $1" ;;
      *) break ;;
    esac
    shift
  done
  [ $# -eq 2 ] || usage_error "need ZIP and DEST"
  zip=$1 dest=$2
  case $zip in -*) zip=./$zip ;; esac
  [ -f "$zip" ] || die "not a file: $1"
  command -v unzip >/dev/null 2>&1 || die "unzip is required"
  command -v sha256sum >/dev/null 2>&1 || die "sha256sum is required"
  if [ -e "$dest" ] && [ -n "$(ls -A -- "$dest")" ]; then die "DEST is not empty: $dest"; fi

  tmp=$(mktemp -d) || die "mktemp failed"
  trap cleanup EXIT

  unzip -Z1 "$zip" > "$tmp/names" || die "not a readable zip: $1"
  while IFS= read -r name; do
    case $name in */) continue ;; esac
    safe_path "$name" || die "unsafe path in zip: $name"
  done < "$tmp/names"

  mkdir -p -- "$dest"
  unzip -q "$zip" -d "$dest" || die "unzip failed"
  [ -f "$dest/MANIFEST.sha256" ] || die "no MANIFEST.sha256 in zip"

  # Every listed file must exist and match its sha256. Every file must be listed.
  : > "$tmp/listed"
  bad=0
  while IFS= read -r line; do
    hash=$(printf '%s\n' "$line" | sed -n 's/^\([0-9a-f]\{64\}\)  .*/\1/p')
    rel=$(printf '%s\n' "$line" | sed -n 's/^[0-9a-f]\{64\}  //p')
    if [ -z "$hash" ] || [ -z "$rel" ]; then die "malformed manifest line: $line"; fi
    safe_path "$rel" || die "unsafe path in manifest: $rel"
    [ -f "$dest/$rel" ] || die "listed file missing: $rel"
    actual=$(sha256sum -- "$dest/$rel") || die "cannot hash: $rel"
    actual=${actual%% *}
    if [ "$actual" != "$hash" ]; then
      printf 'FAIL sha256 %s\n' "$rel" >&2
      bad=$((bad + 1))
    fi
    printf '%s\n' "$rel" >> "$tmp/listed"
  done < "$dest/MANIFEST.sha256"
  LC_ALL=C sort -o "$tmp/listed" "$tmp/listed"
  (cd -- "$dest" && find . -type f ! -name MANIFEST.sha256 | sed 's|^\./||' | LC_ALL=C sort) > "$tmp/found"
  unlisted=$(comm -23 "$tmp/found" "$tmp/listed")
  if [ -n "$unlisted" ]; then
    printf 'FAIL not in manifest: %s\n' "$unlisted" >&2
    bad=$((bad + 1))
  fi
  [ "$bad" -eq 0 ] || die "$bad check(s) failed; nothing restored"
  printf 'sha256 ok: %s files in %s\n' "$(wc -l < "$tmp/listed" | tr -d ' ')" "$dest"

  # Build the plan: SRC TAB TARGET. Targets that exist block --apply.
  : > "$tmp/plan"
  conflicts=0
  while IFS= read -r rel; do
    if ! target=$(target_of "$rel"); then
      printf 'skip %s (no restore target)\n' "$rel"
      continue
    fi
    if [ -e "$target" ] && [ "$replace" -eq 1 ]; then
      if cmp -s -- "$dest/$rel" "$target"; then printf 'same %s\n' "$target"
      else printf 'replace %s\n' "$target"; fi
    elif [ -e "$target" ]; then
      printf 'exists %s (refused with --apply)\n' "$target"
      conflicts=$((conflicts + 1))
    else
      printf 'restore %s -> %s\n' "$rel" "$target"
    fi
    printf '%s%s%s\n' "$rel" "$TAB" "$target" >> "$tmp/plan"
  done < "$tmp/listed"
  printf 'db/ is not restored: stop the writers, then copy it by hand.\n'

  if [ "$apply" -eq 0 ]; then
    printf 'dry run: nothing restored. Add --apply to copy the files above.\n' >&2
    return 0
  fi
  [ "$conflicts" -eq 0 ] || die "refused: $conflicts target(s) exist; nothing copied"

  copied=0
  while IFS="$TAB" read -r rel target; do
    if [ -e "$target" ] && [ "$replace" -eq 1 ] && cmp -s -- "$dest/$rel" "$target"; then continue; fi
    mkdir -p -- "$(dirname -- "$target")"
    cp -- "$dest/$rel" "$target"
    copied=$((copied + 1))
  done < "$tmp/plan"
  printf 'restored %s file(s)\n' "$copied"
}

main "$@"
