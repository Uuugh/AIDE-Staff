#!/bin/sh
# shellcheck disable=SC2154 # the aide_ variables come from paths.sh
# commit.sh - commit and push the changes of AIDE repos, and run task/job branches.
# Shell: POSIX sh (Alpine busybox ok). Needs: git, timeout, grep, sed, cut, chown, mktemp.
# Process source: decision D43. Run with --help.
set -eu
# shellcheck source=/dev/null
. "$(dirname -- "$0")/../../aide-core/scripts/paths.sh"

DEFAULT_REPOS=$(aide_sources)
# Lint the office, or the source clone when the office is read-only.
lint_root=$aide_root
[ -w "$lint_root" ] || lint_root=$aide_source
LINT_DEFAULT="sh '$aide_root/.agents/skills/aide-manager-skill-build-skill/scripts/lint-all.sh' --root '$lint_root'"
NL='
'
# Branch prefix for a job/task (kept in one variable; becomes job/ later).
TASK_PREFIX=task
REPOS=''
MSG=''
HAVE_M=0
JOB=''
STEP=''
DRY=0
APPROVED=0
POS=''
NPOS=0
REPO=''
WT=''
TMP=''

usage() {
  cat <<'EOF'
Usage:
  commit.sh status [--repo PATH]...
  commit.sh commit (-m MESSAGE | --job N) [--step TEXT] [--repo PATH]... [--dry-run | --approved]
  commit.sh task start NAME [--repo PATH]
  commit.sh task merge [--repo PATH] [--dry-run]

Commit and push the changes since the last commit. You write the message.
Default repos: the AIDE-Staff and AIDE-Office clones in HOME/projects, else in the old repo folder.
Run from a worktree of the job's branch when you work in a worktree; --repo is that worktree.

status   Per repo: branch, ahead/behind, and the changed files. "clean" if none.
commit   Per repo with changes, in order:
         1 lint gate (lint-all.sh once; any FAIL stops; WARN is fine)
         2 git add -A (the allowlist in .git/info/exclude limits AIDE-Staff)
         3 secret gate on the added lines (key blocks, tokens, assignments of
           a password or token; the secret is never printed)
         4 commit with the global git identity
         5 push the current branch (60 s timeout, no prompt; -u so the remote
           branch exists)
         6 chown -R 1000:100 (only when run as root)
         7 verify: remote hash equals local HEAD
         --dry-run prints the steps and the files and changes nothing.
         Without --approved it only shows the message and runs as --dry-run.
         Pass --approved only after the user said yes to that message.
task start NAME   Create and switch to branch task/NAME (NAME: a-z, 0-9, hyphen;
                  the prefix is kept in one variable in the script).
                  Refuses with uncommitted changes or if the branch exists.
                  WARNING: all sessions share the clone. A branch switch changes
                  the files for every session. In a worktree flow, use a worktree
                  of the job's branch instead.
task merge        On a task/NAME branch only. Refuses with uncommitted changes.
                  Merges the branch into main with --no-ff -m "Merge BRANCH",
                  pushes main, deletes only the LOCAL branch (the remote branch
                  stays as history), chown, verify. Works from a worktree of the
                  job's branch or from the shared clone.

Options: -m, --message TEXT   commit message (not empty)
         --job N              message is "Job N: <title>", the title of job N in staff.db
                              (read only); not with -m. Unknown job: exit 1. Not a number: exit 2.
         --step TEXT          with --job N, append " - TEXT" to the subject (for the
                              several commits of one job); not with -m. Empty: exit 2.
         --repo PATH          repo to use; repeat for more (task: one)
         --dry-run            show the steps, change nothing
         -h, --help           this text
Environment: AIDE_LINT_CMD replaces the lint gate command (for tests).
             AIDE_STATE_DIR is the folder of staff.db (default HOME/.local/state/aide).
Exit: 0 ok, 1 runtime problem or refused, 2 usage error.
EOF
}

usage_error() { printf 'commit.sh: %s\n' "$*" >&2; printf 'Try: commit.sh --help\n' >&2; exit 2; }
die() { printf 'commit.sh: %s\n' "$*" >&2; exit 1; }
step() { printf '[%s] %s\n' "$1" "$2"; }
would() { printf '[dry-run] would: %s\n' "$*"; }

cleanup() {
  if [ -n "$TMP" ] && [ -d "$TMP" ]; then rm -rf -- "$TMP"; fi
}

g() { git -c safe.directory='*' -C "$REPO" "$@"; }
gnet() { GIT_TERMINAL_PROMPT=0 timeout 60 git -c safe.directory='*' -C "$REPO" "$@"; }

add_repo() { REPOS="${REPOS:+$REPOS$NL}$1"; }
add_pos() { POS="${POS:+$POS$NL}$1"; NPOS=$((NPOS + 1)); }

parse_opts() {
  while [ $# -gt 0 ]; do
    case $1 in
      -h|--help) usage; exit 0 ;;
      -m|--message)
        [ $# -ge 2 ] || usage_error "missing value for $1"
        MSG=$2; HAVE_M=1; shift 2 ;;
      --message=*) MSG=${1#*=}; HAVE_M=1; shift ;;
      --job)
        [ $# -ge 2 ] || usage_error "missing value for --job"
        JOB=$2; shift 2 ;;
      --job=*) JOB=${1#*=}; shift ;;
      --step)
        [ $# -ge 2 ] || usage_error "missing value for --step"
        STEP=$2; shift 2 ;;
      --step=*) STEP=${1#*=}; shift ;;
      --repo)
        [ $# -ge 2 ] || usage_error "missing value for --repo"
        add_repo "$2"; shift 2 ;;
      --repo=*) add_repo "${1#*=}"; shift ;;
      --dry-run) DRY=1; shift ;;
      --approved) APPROVED=1; shift ;;
      --) shift
          while [ $# -gt 0 ]; do add_pos "$1"; shift; done ;;
      -*) usage_error "unknown option: $1" ;;
      *) add_pos "$1"; shift ;;
    esac
  done
}

need_cmds() {
  for c in "$@"; do
    command -v "$c" >/dev/null 2>&1 || die "$c is required"
  done
}

use_repo() {
  REPO=$1
  [ -d "$REPO" ] || die "not a directory: $REPO"
  g rev-parse --git-dir >/dev/null 2>&1 || die "not a git repository: $REPO"
  WT=$(g rev-parse --show-toplevel)
}

cur_branch() {
  g symbolic-ref --short -q HEAD || die "detached HEAD in $REPO"
}

porcelain() { g -c core.quotepath=off status --porcelain -uall; }

has_upstream() { g rev-parse --abbrev-ref --symbolic-full-name '@{u}' >/dev/null 2>&1; }

# ---- status ----
cmd_status() {
  parse_opts "$@"
  [ "$NPOS" -eq 0 ] || usage_error "unexpected argument for status"
  { [ "$HAVE_M" -eq 0 ] && [ "$DRY" -eq 0 ]; } || usage_error "status takes only --repo"
  [ -n "$REPOS" ] || REPOS=$DEFAULT_REPOS
  need_cmds git
  set -f; IFS=$NL
  # shellcheck disable=SC2086
  set -- $REPOS
  IFS=' 	'$NL; set +f
  rc=0
  for r in "$@"; do
    printf '== %s\n' "$r"
    if ! { [ -d "$r" ] && git -c safe.directory='*' -C "$r" rev-parse --git-dir >/dev/null 2>&1; }; then
      printf 'commit.sh: not a git repository: %s\n' "$r" >&2; rc=1; continue
    fi
    use_repo "$r"
    br=$(g symbolic-ref --short -q HEAD || printf 'DETACHED')
    if has_upstream; then
      counts=$(g rev-list --left-right --count '@{u}...HEAD')
      behind=${counts%%[!0-9]*}
      ahead=${counts##*[!0-9]}
      printf 'branch: %s  ahead: %s  behind: %s\n' "$br" "$ahead" "$behind"
    else
      printf 'branch: %s  (no upstream)\n' "$br"
    fi
    ch=$(porcelain)
    if [ -z "$ch" ]; then printf 'clean\n'; else printf '%s\n' "$ch"; fi
  done
  return "$rc"
}

# ---- gates ----
gate_lint() {
  cmd=${AIDE_LINT_CMD:-$LINT_DEFAULT}
  step gate "lint: $cmd"
  out=$TMP/lint.out
  lrc=0
  (cd "$aide_root" 2>/dev/null || true; sh -c "$cmd") </dev/null >"$out" 2>&1 || lrc=$?
  if grep -E '^FAIL' "$out" >&2; then die "lint gate failed (FAIL lines above)"; fi
  if grep -Eq 'fail=[1-9]' "$out"; then die "lint gate failed: $(tail -n 1 "$out")"; fi
  [ "$lrc" -eq 0 ] || die "lint gate failed: command exit $lrc"
  printf '    %s\n' "$(tail -n 1 "$out")"
}

# Print the added lines of one changed file to stdout. $1 status code, $2 path.
added_lines() {
  code=$1; f=$2
  if [ "$DRY" -eq 1 ]; then
    case $code in
      '??') [ -f "$WT/$f" ] && cat -- "$WT/$f"; return 0 ;;
    esac
    if g rev-parse -q --verify HEAD >/dev/null 2>&1; then
      g diff HEAD -U0 -- "$f" | sed -n '/^+++/!s/^+//p'
    else
      g diff --cached -U0 -- "$f" | sed -n '/^+++/!s/^+//p'
    fi
  else
    g diff --cached -U0 -- "$f" | sed -n '/^+++/!s/^+//p'
  fi
}

# scan_one LABEL REGEX PATH: look in $TMP/added; set found=1 on a hit.
scan_one() {
  if grep -aEiq -e "$2" "$TMP/added"; then
    printf 'commit.sh: secret gate: %s in file %s (value not shown)\n' "$1" "$3" >&2
    found=1
  fi
}

# Patterns are split in the source so that this file does not match itself.
gate_secrets() {
  step gate "secret scan of the added lines"
  p1='BEGIN [A-Z ]*PRIV''ATE KEY'
  p2='gh[pousr]_[A-Za-z0-9]{16,}'
  p3='github_''pat_[A-Za-z0-9_]{16,}'
  p4='(^|[^A-Za-z0-9])s''k-[A-Za-z0-9_-]{16,}'
  q="'\""
  # shellcheck disable=SC2016
  p5='(^|[^A-Za-z0-9_])(pass''word|tok''en)[[:space:]]*=[[:space:]]*['$q']?[^[:space:]'$q'$({]{4,}'
  found=0
  lines=$(porcelain)
  set -f; IFS=$NL
  # shellcheck disable=SC2086
  set -- $lines
  IFS=' 	'$NL; set +f
  for line in "$@"; do
    rest=${line#???}
    code=${line%" $rest"}
    path=${rest##* -> }
    added_lines "$code" "$path" >"$TMP/added" 2>/dev/null || true
    scan_one 'private key block' "$p1" "$path"
    scan_one 'GitHub token (gh*_)' "$p2" "$path"
    scan_one 'GitHub token (github_pat_)' "$p3" "$path"
    scan_one 'API key (sk-)' "$p4" "$path"
    scan_one 'password or token assignment' "$p5" "$path"
  done
  [ "$found" -eq 0 ] || die "secret gate failed in $REPO; fix the file, then run again"
  printf '    no secrets found\n'
}

do_chown() {
  if [ "$(id -u)" -eq 0 ]; then
    step chown "chown -R 1000:100 $REPO"
    chown -R 1000:100 "$REPO" || die "chown failed in $REPO"
  else
    step chown "skipped (not root)"
  fi
}

verify_branch() {
  b=$1
  localh=$(g rev-parse HEAD)
  if ! rout=$(gnet ls-remote origin "refs/heads/$b"); then die "ls-remote failed for $b"; fi
  remoteh=$(printf '%s\n' "$rout" | head -n 1 | cut -f1)
  step verify "local  $localh"
  step verify "remote ${remoteh:-none}"
  [ "$localh" = "$remoteh" ] || die "remote hash differs from local HEAD for $b"
  printf '    hashes match\n'
}

push_branch() {
  b=$1
  step push "git push -u origin $b (60 s timeout)"
  gnet push -u origin "$b" || die "push failed for $b"
}

# ---- commit ----
# Sets MSG to "Job N: title" from the jobs table of staff.db (read only).
# With --step TEXT, append " - TEXT" for the several commits of one job.
job_message() {
  case $JOB in ''|*[!0-9]*) usage_error "--job needs a job number, got: $JOB" ;; esac
  db=${AIDE_STATE_DIR:-${HOME}/.local/state/aide}/staff.db
  [ -f "$db" ] || die "staff.db not found: $db"
  need_cmds python3
  title=$(python3 -I -c "
import sqlite3, sys
c = sqlite3.connect('file:' + sys.argv[1] + '?mode=ro', uri=True)
r = c.execute('select title from jobs where job_id=?', (int(sys.argv[2]),)).fetchone()
if r is None or not (r[0] or '').strip():
    sys.exit(3)
print(' '.join(r[0].split()))
" "$db" "$JOB") || die "job $JOB not found or has no title in $db"
  MSG="Job $((JOB + 0)): $title"
  if [ -n "$STEP" ]; then
    case $STEP in *[![:space:]]*) ;; *) usage_error "the --step text is empty" ;; esac
    MSG="$MSG - $STEP"
  fi
}

cmd_commit() {
  parse_opts "$@"
  [ "$NPOS" -eq 0 ] || usage_error "unexpected argument for commit"
  [ -z "$STEP" ] || [ "$HAVE_M" -eq 0 ] || usage_error "--step cannot be used with -m"
  [ -z "$JOB" ] || [ "$HAVE_M" -eq 0 ] || usage_error "--job and -m exclude each other"
  [ -z "$STEP" ] || [ -n "$JOB" ] || usage_error "--step needs --job N"
  [ -n "$JOB" ] || [ "$HAVE_M" -eq 1 ] || usage_error "commit needs -m MESSAGE or --job N"
  [ -z "$JOB" ] || job_message
  case $MSG in *[![:space:]]*) ;; *) usage_error "the commit message is empty" ;; esac
  [ -n "$REPOS" ] || REPOS=$DEFAULT_REPOS
  [ "$APPROVED" -eq 1 ] || DRY=1
  printf 'PROPOSED COMMIT MESSAGE:\n%s\n\n' "$MSG"
  [ "$APPROVED" -eq 1 ] || printf 'Not approved: nothing is changed. Ask the user, then run again with --approved.\n'
  need_cmds git grep sed cut head
  [ "$DRY" -eq 1 ] || need_cmds timeout
  TMP=$(mktemp -d)

  work=''
  set -f; IFS=$NL
  # shellcheck disable=SC2086
  set -- $REPOS
  IFS=' 	'$NL; set +f
  for r in "$@"; do
    printf '== %s\n' "$r"
    use_repo "$r"
    ch=$(porcelain)
    if [ -z "$ch" ]; then printf 'clean, nothing to commit\n'; continue; fi
    printf '%s\n' "$ch"
    work="${work:+$work$NL}$r"
  done
  [ -n "$work" ] || { printf 'nothing to commit\n'; return 0; }

  gate_lint

  set -f; IFS=$NL
  # shellcheck disable=SC2086
  set -- $work
  IFS=' 	'$NL; set +f
  for r in "$@"; do
    use_repo "$r"
    printf '== %s (gates)\n' "$r"
    if [ "$DRY" -eq 1 ]; then
      would "git add -A"
    else
      step add "git add -A"
      g add -A
    fi
    gate_secrets
  done

  for r in "$@"; do
    use_repo "$r"
    br=$(cur_branch)
    printf '== %s (branch %s)\n' "$r" "$br"
    if [ "$DRY" -eq 1 ]; then
      would "git commit -m \"$MSG\""
      would "git push origin $br (60 s timeout)"
      would "chown -R 1000:100 $REPO (root only)"
      would "verify: ls-remote hash equals local HEAD"
      continue
    fi
    { [ -n "$(g config user.name || true)" ] && [ -n "$(g config user.email || true)" ]; } \
      || die "no global git identity (user.name, user.email)"
    step commit "git commit -m ..."
    g commit -q -m "$MSG" || die "commit failed in $REPO"
    printf '    %s\n' "$(g log -1 --format='%h %s')"
    push_branch "$br"
    do_chown
    verify_branch "$br"
    printf "COMMIT MESSAGE (give this to the user): %s\n%s\n" "$(g log -1 --format=%h)" "$(g log -1 --format=%B)"
  done
}

# ---- task ----
cmd_task() {
  [ $# -gt 0 ] || usage_error "task needs start or merge"
  sub=$1; shift
  case $sub in
    start|merge) ;;
    -h|--help) usage; return 0 ;;
    *) usage_error "unknown task command: $sub" ;;
  esac
  parse_opts "$@"
  { [ "$HAVE_M" -eq 0 ] && [ -z "$JOB" ]; } || usage_error "task takes no -m or --job"
  case $REPOS in *"$NL"*) usage_error "task takes one --repo" ;; esac
  [ -n "$REPOS" ] || REPOS=${DEFAULT_REPOS%%"$NL"*}
  REPO=$REPOS
  need_cmds git
  TMP=$(mktemp -d)
  if [ "$sub" = start ]; then task_start; else task_merge; fi
}

task_start() {
  [ "$NPOS" -eq 1 ] || usage_error "task start needs exactly one NAME"
  [ "$DRY" -eq 0 ] || usage_error "task start has no --dry-run"
  name=$POS
  case $name in
    ''|-*|*[!a-z0-9-]*) usage_error "NAME must be lowercase letters, digits and hyphens" ;;
  esac
  printf 'WARNING: all sessions share the clone. A branch switch changes the files for every session.\n' >&2
  use_repo "$REPO"
  [ -z "$(porcelain)" ] || die "uncommitted changes in $REPO; commit them first"
  if g rev-parse -q --verify "refs/heads/$TASK_PREFIX/$name" >/dev/null 2>&1; then
    die "branch $TASK_PREFIX/$name exists"
  fi
  from=$(cur_branch)
  step branch "git checkout -b $TASK_PREFIX/$name (from $from)"
  g checkout -q -b "$TASK_PREFIX/$name" || die "cannot create $TASK_PREFIX/$name"
  printf '    now on %s\n' "$(cur_branch)"
}

# Merge the current task branch into main with a merge commit, push main, and
# delete only the LOCAL task branch. The remote branch stays as history.
# Works from a worktree of the job's branch: when the shared clone has the
# branch checked out, main is switched in the worktree instead.
task_merge() {
  [ "$NPOS" -eq 0 ] || usage_error "task merge takes no NAME"
  use_repo "$REPO"
  br=$(cur_branch)
  case $br in
    "$TASK_PREFIX"/?*) ;;
    *) die "not on a $TASK_PREFIX branch (on $br); task merge works only on $TASK_PREFIX/NAME" ;;
  esac
  [ -z "$(porcelain)" ] || die "uncommitted changes in $REPO; commit them first"
  g rev-parse -q --verify "refs/heads/$br" >/dev/null 2>&1 || die "no local branch $br in $REPO"
  mrepo=$REPO
  common=$(g rev-parse --git-common-dir 2>/dev/null || true)
  case $common in /*) ;; *) common=$(cd "$REPO" && cd "$common" && pwd) ;; esac
  mainwork=$common
  case $mainwork in */.git) mainwork=${mainwork%/.git} ;; */.git/worktrees/*) ;; esac
  mainwt=''
  if [ -d "$mainwork" ] && git -c safe.directory='*' -C "$mainwork" rev-parse --git-dir >/dev/null 2>&1; then
    mb=$(git -c safe.directory='*' -C "$mainwork" symbolic-ref --short -q HEAD 2>/dev/null || true)
    if [ "$mb" = "main" ]; then
      mainwt=$mainwork
    fi
  fi
  if [ -z "$mainwt" ]; then
    line=$(g worktree list --porcelain | awk -v b="refs/heads/main" '
      $1=="worktree"{wt=$2} $1=="branch" && $2==b{print wt; exit}')
    if [ -n "$line" ]; then
      mainwt=$line
    fi
  fi
  if [ -n "$mainwt" ] && [ "$mainwt" != "$REPO" ]; then
    mrepo=$mainwt
  fi
  if [ "$DRY" -eq 1 ]; then
    would "git -C $mrepo checkout/switch to main and merge --no-ff $br -m \"Merge $br\""
    would "git push origin main (60 s timeout)"
    would "git branch -d $br (local only; remote $br stays as history)"
    would "chown -R 1000:100 $mrepo (root only); verify main hashes"
    return 0
  fi
  need_cmds timeout
  mbnow=$(git -c safe.directory='*' -C "$mrepo" symbolic-ref --short -q HEAD 2>/dev/null || true)
  if [ "$mbnow" != "main" ]; then
    [ -z "$(git -c safe.directory='*' -C "$mrepo" status --porcelain -uall 2>/dev/null)" ] || die "uncommitted changes in $mrepo; commit them first"
    step switch "git -C $mrepo checkout main"
    git -c safe.directory='*' -C "$mrepo" checkout -q main || die "cannot switch $mrepo to main"
  fi
  step merge "git merge --no-ff $br -m \"Merge $br\""
  if ! git -c safe.directory='*' -C "$mrepo" merge --no-ff -m "Merge $br" "$br"; then
    git -c safe.directory='*' -C "$mrepo" merge --abort >/dev/null 2>&1 || true
    die "merge of $br into main failed (conflict or git error); fix it in $mrepo, then retry"
  fi
  step push "git push -u origin main (60 s timeout)"
  GIT_TERMINAL_PROMPT=0 timeout 60 git -c safe.directory='*' -C "$mrepo" push -u origin main || die "push failed for main"
  # Remove the worktree that had this branch checked out (if any, not the main repo).
  wtpath=''
  line=$(git -c safe.directory='*' -C "$mrepo" worktree list --porcelain | awk -v b="refs/heads/$br" '
    $1=="worktree"{wt=$2} $1=="branch" && $2==b{print wt; exit}')
  if [ -n "$line" ] && [ "$line" != "$mrepo" ]; then
    wtpath=$line
  fi
  if [ -n "$wtpath" ]; then
    step delete "git worktree remove $wtpath (local worktree)"
    # Leave the worktree directory before removing it when running from inside it.
    cd "$mrepo" 2>/dev/null || cd /
    git -c safe.directory='*' -C "$mrepo" worktree remove "$wtpath" || die "cannot remove worktree $wtpath"
  fi
  step delete "git branch -d $br (local only; remote kept as history)"
  git -c safe.directory='*' -C "$mrepo" branch -d "$br" || die "cannot delete local $br"
  step delete "remote branch $br kept (no delete)"
  REPO=$mrepo
  do_chown
  verify_branch main
}

main() {
  trap cleanup EXIT
  [ $# -gt 0 ] || usage_error "missing command"
  cmd=$1; shift
  case $cmd in
    -h|--help|help) usage ;;
    status) cmd_status "$@" ;;
    commit) cmd_commit "$@" ;;
    task) cmd_task "$@" ;;
    *) usage_error "unknown command: $cmd" ;;
  esac
}

main "$@"
