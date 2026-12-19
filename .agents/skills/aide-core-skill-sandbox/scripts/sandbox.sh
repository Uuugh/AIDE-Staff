#!/bin/sh
# Prepare a job for the AIDE sandbox and read its results. It does not run the job:
# the user runs "aide-sandbox" on the host.
set -eu

BOX=${AIDE_SANDBOX_DIR:-${AIDE_HOME:-/home/aide}/sandbox}

usage() {
  cat <<'EOF'
Usage: sandbox.sh new --job FILE [--code DIR]   write job.md and code/ (replaces the old job)
       sandbox.sh run                           start the job through the runner and print the result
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
  printf 'Job ready in %s. Run: sandbox.sh run (or the user runs aide-sandbox)\n' "$BOX"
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

# Start the job through the runner container: it deletes the file "run" and starts the sandbox.
run_job() {
  [ $# -eq 0 ] || usage_error "run takes no argument"
  { [ -f "$BOX/job.md" ] && [ ! -L "$BOX/job.md" ]; } || die "no job: run sandbox.sh new first"
  [ ! -e "$BOX/run" ] || die "a start request is already waiting: the runner is not running? The user must run: aide-sandbox"
  rm -rf -- "$BOX/out"
  : > "$BOX/run"
  wait=${SANDBOX_TIMEOUT:-900}
  i=0
  while [ -e "$BOX/run" ]; do
    i=$((i + 1))
    if [ "$i" -gt 15 ]; then
      rm -f -- "$BOX/run"
      die "the runner did not take the request in 30 s. It is not installed or not running. The user must run: aide-sandbox"
    fi
    sleep 2
  done
  printf 'Runner started the sandbox. Waiting for out/status (up to %s s).\n' "$((wait + 120))"
  i=0
  while [ ! -f "$BOX/out/status" ]; do
    i=$((i + 5))
    [ "$i" -le "$((wait + 120))" ] || die "no result after $((wait + 120)) s. Look at $BOX/out-runner.log"
    sleep 5
  done
  show_result
}

case ${1:-} in
  new) shift; new_job "$@" ;;
  run) shift; run_job "$@" ;;
  result) shift; show_result "$@" ;;
  -h|--help) usage ;;
  *) usage_error "need new, run or result" ;;
esac
