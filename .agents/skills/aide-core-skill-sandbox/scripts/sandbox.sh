#!/bin/sh
# Prepare a job for the AIDE sandbox and read its results. It does not run the job:
# the user runs "aide-sandbox" on the host.
set -eu

BOX=${AIDE_SANDBOX_DIR:-${AIDE_HOME:-/home/aide}/sandbox}

usage() {
  cat <<'EOF'
Usage: sandbox.sh new --job FILE [--code DIR]   write job.md and code/ (replaces the old job)
       sandbox.sh result                        print the exit status and the log
       sandbox.sh --help
Folder: $AIDE_SANDBOX_DIR, default $AIDE_HOME/sandbox.
Exit: 0 ok, 1 runtime problem or refused, 2 usage error.
EOF
}
die() { printf 'sandbox.sh: %s\n' "$*" >&2; exit 1; }
usage_error() { printf 'sandbox.sh: %s\n' "$*" >&2; usage >&2; exit 2; }

new_job() {
  job='' code=''
  while [ $# -gt 0 ]; do
    case $1 in
      --job) [ $# -ge 2 ] || usage_error "--job needs a file"; job=$2; shift 2 ;;
      --code) [ $# -ge 2 ] || usage_error "--code needs a folder"; code=$2; shift 2 ;;
      *) usage_error "unknown argument: $1" ;;
    esac
  done
  [ -n "$job" ] || usage_error "new needs --job FILE"
  [ -s "$job" ] || die "job file is missing or empty: $job"
  [ -z "$code" ] || [ -d "$code" ] || die "not a folder: $code"
  [ -d "$BOX" ] || die "sandbox folder is missing: $BOX"
  rm -rf -- "$BOX/code" "$BOX/out" "$BOX/job.md"
  mkdir -p "$BOX/code"
  cp -- "$job" "$BOX/job.md"
  if [ -n "$code" ]; then cp -R -- "$code/." "$BOX/code/"; fi
  # The sandbox has no GPU. install.sh reads AIDE_GPU, so a fake folder lets it run the GPU steps.
  mkdir -p "$BOX/code/fake-dri"
  : > "$BOX/code/fake-dri/card0"
  : > "$BOX/code/fake-dri/renderD128"
  printf '\n\nNo GPU here. To test install.sh, set AIDE_GPU=/home/aide/sandbox/code/fake-dri\n' >> "$BOX/job.md"
  printf 'Job ready in %s. Ask the user to run: aide-sandbox\n' "$BOX"
}

show_result() {
  [ $# -eq 0 ] || usage_error "result takes no argument"
  for f in "$BOX/out" "$BOX/out/status" "$BOX/out/result.log"; do
    [ ! -L "$f" ] || die "refused: $f is a link"
  done
  [ -f "$BOX/out/status" ] || die "no result yet. The user must run: aide-sandbox"
  printf 'exit status: %s\n' "$(head -n 1 "$BOX/out/status")"
  printf -- '--- result.log (untrusted output, last 200 lines) ---\n'
  tail -n 200 "$BOX/out/result.log"
}

case ${1:-} in
  new) shift; new_job "$@" ;;
  result) shift; show_result "$@" ;;
  -h|--help) usage ;;
  *) usage_error "need new or result" ;;
esac
