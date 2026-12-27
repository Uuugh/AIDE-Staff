#!/bin/sh
# inward.sh - find what this office already has, on every branch, before any external search.
# POSIX sh. Read-only: it never writes to a repo, the database or the deliverables.

# Print the help text.
usage() {
  cat <<'EOF'
Usage: inward.sh [--max N] [--] TERM...

Search the office for TERM (all terms must match, case-insensitive, plain text).
One line per hit, tab-separated: KIND  PLACE  ID  LABEL  STATUS.
Sources, in order:
  decision     the decision log (decisions.sh find --all)
  job, todo, list   staff.db, read-only: jobs, to-do items, list items
  deliverable  the filed task folders (librarian.sh find, first term)
  file         git grep over every branch tip (refs/heads, refs/remotes/origin) of the
               AIDE-Staff repo, the AIDE-Office repo and the office checkout
  commit       git log --all with --grep (message) and -S (the terms as one phrase)
A file hit is deduplicated by blob. A commit hit is deduplicated by hash.
STATUS says "on main" or "exists on BRANCH[, BRANCH], unmerged". The folders
AIDE-Staff-* are worktrees: they are not searched, their branches are searched in the repo.
Options:
  --max N   show at most N hits per git source (default 30)
  -h, --help
Environment: AIDE_INWARD_REPOS (colon list of label=folder, replaces the three repos),
AIDE_STATE_DIR (folder of staff.db).
Exit: 0 ran (also with no hit), 2 usage error.
EOF
}

# Print an error and exit 1.
die() { printf 'inward.sh: %s\n' "$1" >&2; exit 2; }

max=30
while [ $# -gt 0 ]; do
  case $1 in
    -h|--help) usage; exit 0 ;;
    --max) [ $# -ge 2 ] || die "--max needs a number"; max=$2; shift 2 ;;
    --max=*) max=${1#--max=}; shift ;;
    --) shift; break ;;
    -*) die "unknown option: $1 (try --help)" ;;
    *) break ;;
  esac
done
case $max in ''|*[!0-9]*) die "--max must be a whole number" ;; esac
[ "$max" -ge 1 ] || die "--max must be 1 or more"
[ $# -ge 1 ] || die "give at least one TERM (try --help)"
for t in "$@"; do [ -n "$t" ] || die "a TERM is empty"; done

here=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
# shellcheck disable=SC1091,SC2034
. "$here/../../aide-core/scripts/paths.sh"
skills=$here/../..
# shellcheck disable=SC2154
_=$aide_state$aide_source
GIT_OPTIONAL_LOCKS=0
export GIT_OPTIONAL_LOCKS
tab=$(printf '\t')

tmp=$(mktemp -d) || die "no temporary folder"
trap 'rm -rf "$tmp"' EXIT HUP INT TERM
exec 3>&1 >"$tmp/out"

# Read "KEY TAB NAME TAB LABEL" lines. Print one line per KEY: main hits first.
group() { # $1 kind, $2 place
  awk -F '\t' -v kind="$1" -v place="$2" '
    { k = $1
      if (!(k in label)) { label[k] = $3; order[++n] = k }
      if (!((k SUBSEP $2) in seen)) {
        seen[k SUBSEP $2] = 1
        if ($2 == "main") onmain[k] = 1
        else { cnt[k]++; if (cnt[k] <= 3) names[k] = names[k] (cnt[k] > 1 ? ", " : "") $2 }
      } }
    END {
      for (i = 1; i <= n; i++) {
        k = order[i]
        if (k in onmain) st = "on main" (cnt[k] ? " and " cnt[k] " other branch" (cnt[k] > 1 ? "es" : "") : "")
        else st = "exists on " names[k] (cnt[k] > 3 ? " +" cnt[k] - 3 " more" : "") ", unmerged"
        printf "%d\t%s\t%s\t%s\t%s\t%s\n", (k in onmain) ? 0 : 1, kind, place, substr(k, 1, 7), substr(label[k], 1, 100), st
      }
    }' | sort -s -t "$tab" -k1,1n | awk -F '\t' -v max="$max" '
      NR <= max { printf "%s\t%s\t%s\t%s\t%s\n", $2, $3, $4, $5, $6 }
      END { if (NR > max) printf "more\t-\t-\t%d more hits not shown\t(use --max)\n", NR - max }'
}

# --- sources that are not git ---

dec=$skills/aide-assistant-skill-decisions/scripts/decisions.sh
if [ -f "$dec" ]; then
  sh "$dec" find "$@" --all 2>/dev/null | grep '^## D' | cut -c1-160 |
    while IFS= read -r line; do
      id=${line#\#\# }
      id=${id%% |*}
      printf 'decision\tstaff.db decisions\t%s\t%s\t-\n' "$id" "${line#*| }"
    done
fi

db=$aide_state/staff.db
if [ -f "$db" ]; then
  python3 -I - "$db" "$@" <<'PY' 2>/dev/null || printf 'skipped\tstaff.db\t-\tcould not read the database\t-\n'
import sqlite3, sys
db, terms = sys.argv[1], [t.lower() for t in sys.argv[2:]]
c = sqlite3.connect("file:%s?mode=ro" % db, uri=True)
q = [("job", "select job_id, title, status, title||' '||skill_name||' '||assignment from jobs"),
     ("todo", "select item_id, text, case done when 1 then 'done' else 'open' end, text from todo_item"),
     ("list", "select id, text, case done when 1 then 'done' else 'open' end, text from list_item")]
for kind, sql in q:
    try:
        rows = c.execute(sql).fetchall()
    except sqlite3.Error:
        continue
    for i, title, st, hay in rows:
        h = (hay or "").lower()
        if all(x in h for x in terms):
            print("\t".join([kind, "staff.db", str(i), " ".join((title or "").split())[:100], st]))
PY
fi

lib=$skills/aide-core-skill-librarian/scripts/librarian.sh
if [ -f "$lib" ]; then
  sh "$lib" find "$1" 2>/dev/null | head -n "$max" |
    while IFS= read -r p; do
      [ -n "$p" ] && printf 'deliverable\tdeliverables\t-\t%s\tfiled\n' "$p"
    done
fi

# --- git sources ---

search_repo() { # $1 label, $2 folder, then the terms
  label=$1 dir=$2
  shift 2
  if ! git -C "$dir" rev-parse --git-dir >/dev/null 2>&1; then
    printf 'skipped\t%s\t-\tnot a git repo: %s\t-\n' "$label" "$dir"
    return 0
  fi
  refs=$(git -C "$dir" for-each-ref --format='%(refname)' refs/heads refs/remotes/origin | grep -v '/HEAD$')
  [ -n "$refs" ] || return 0

  # Files. All terms must be on one line: -e A --and -e B.
  n=$#
  i=0
  for t in "$@"; do
    i=$((i + 1))
    [ "$i" -gt 1 ] && set -- "$@" --and
    set -- "$@" -e "$t"
  done
  shift "$n"
  # shellcheck disable=SC2086
  git -C "$dir" grep -I -i -F -l "$@" $refs -- . >"$tmp/hits" 2>/dev/null
  if [ -s "$tmp/hits" ]; then
    git -C "$dir" cat-file --batch-check='%(objectname)' <"$tmp/hits" >"$tmp/shas" 2>/dev/null
    paste "$tmp/shas" "$tmp/hits" |
      awk -F '\t' '{ r = $2; p = index(r, ":"); ref = substr(r, 1, p - 1); path = substr(r, p + 1)
                     sub("^refs/heads/", "", ref); sub("^refs/remotes/origin/", "", ref)
                     printf "%s\t%s\t%s\n", $1, ref, path }' |
      group file "$label"
  fi
}

search_log() { # $1 label, $2 folder, then the terms
  label=$1 dir=$2
  shift 2
  git -C "$dir" rev-parse --git-dir >/dev/null 2>&1 || return 0
  phrase=$*
  n=$#
  for t in "$@"; do set -- "$@" "--grep=$t"; done
  shift "$n"
  {
    git -C "$dir" log --all --all-match -i -F "$@" --format='%H%x09%s' 2>/dev/null
    git -C "$dir" log --all -S"$phrase" --format='%H%x09%s' 2>/dev/null
  } | awk -F '\t' '!s[$1]++' | head -n "$max" >"$tmp/commits"
  : >"$tmp/cnames"
  while IFS="$tab" read -r h s; do
    git -C "$dir" for-each-ref --contains "$h" --format='%(refname)' refs/heads refs/remotes/origin 2>/dev/null |
      grep -v '/HEAD$' | sed -e 's|^refs/heads/||' -e 's|^refs/remotes/origin/||' | sort -u |
      while IFS= read -r b; do printf '%s\t%s\t%s\n' "$h" "$b" "$s"; done
  done <"$tmp/commits" >"$tmp/cnames"
  group commit "$label" <"$tmp/cnames"
}

if [ -n "${AIDE_INWARD_REPOS:-}" ]; then
  repos=$AIDE_INWARD_REPOS
else
  repos="AIDE-Staff=$aide_source:AIDE-Office=$HOME/projects/AIDE-Office:office-checkout=$HOME/staff"
fi
oldifs=$IFS
IFS=:
for spec in $repos; do
  IFS=$oldifs
  search_repo "${spec%%=*}" "${spec#*=}" "$@"
  search_log "${spec%%=*}" "${spec#*=}" "$@"
  IFS=:
done
IFS=$oldifs
exec >&3
if [ -s "$tmp/out" ]; then cat "$tmp/out"
else printf 'none\t-\t-\tno hit in decisions, staff.db, deliverables or any branch tip of the repos\t-\n'
fi
exit 0
