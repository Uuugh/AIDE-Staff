#!/bin/sh
# test-workflow-lint.sh - test workflow-lint.sh with bad input in a scratch office.
# Shell: POSIX sh. Needs: mktemp, mkdir, printf, rm, grep.
set -eu
here=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
lint=$here/workflow-lint.sh
root=$(mktemp -d)
trap 'rm -rf "$root"' EXIT HUP INT TERM
sk=$root/.agents/skills
failed=0

mk() { mkdir -p "$sk/$1"; printf -- '---\nname: %s\n---\n' "$1" > "$sk/$1/SKILL.md"; }
expect() { # label want-exit want-text name
  out=$(sh "$lint" --root "$root" "$4" 2>&1) && rc=0 || rc=$?
  if [ "$rc" -ne "$2" ] || { [ -n "$3" ] && ! printf '%s' "$out" | grep -q -- "$3"; }; then
    printf 'FAIL  %s (rc=%s)\n%s\n' "$1" "$rc" "$out"; failed=$((failed + 1))
  else printf 'ok    %s\n' "$1"; fi
}

mk aide-good; printf 'Workflow of aide-good. Source: x.\n1. Do it\n2. Ask the user [gate]\n' > "$sk/aide-good/workflow.txt"
mk aide-nofile
mk aide-notitle; printf '1. Do it\n' > "$sk/aide-notitle/workflow.txt"
mk aide-wrongtitle; printf 'Workflow of other. Source: x.\n1. Do it\n' > "$sk/aide-wrongtitle/workflow.txt"
mk aide-skip; printf 'Workflow of aide-skip. Source: x.\n1. A\n3. B\n' > "$sk/aide-skip/workflow.txt"
mk aide-nonum; printf 'Workflow of aide-nonum. Source: x.\n1. A\nB\n' > "$sk/aide-nonum/workflow.txt"
mk aide-gatemid; printf 'Workflow of aide-gatemid. Source: x.\n1. A [gate] b\n' > "$sk/aide-gatemid/workflow.txt"
mk aide-gateonly; printf 'Workflow of aide-gateonly. Source: x.\n1. [gate]\n' > "$sk/aide-gateonly/workflow.txt"
mk aide-sub; printf 'Workflow of aide-sub. Source: x.\n1. Load aide-good\n' > "$sk/aide-sub/workflow.txt"
mk aide-research; printf 'Workflow of aide-research. Source: x.\n1. Read the rules\n2. Dispatch a research job with run_job.py dispatch (aide-researcher, tier deep) when needed. Otherwise write "no research needed: reason". [gate]\n3. Build\n' > "$sk/aide-research/workflow.txt"

expect 'good file passes' 0 'workflow-lint: 0 FAIL' aide-good
expect 'research dispatch step with gate passes' 0 'workflow-lint: 0 FAIL' aide-research
expect 'missing file' 1 'R202' aide-nofile
expect 'no title line' 1 'line 1 must be' aide-notitle
expect 'wrong title name' 1 'line 1 must be' aide-wrongtitle
expect 'skipped number' 1 'expected 2' aide-skip
expect 'line without number' 1 'not "N. text"' aide-nonum
expect 'gate not last' 1 'gate:' aide-gatemid
expect 'gate without text' 1 'gate:' aide-gateonly
expect 'load of a skill' 1 'D112' aide-sub
expect 'no such skill' 2 '' aide-nothing
expect 'bad option' 2 'unknown option' --bogus
expect 'path in name' 2 'bad name' ../x
out=$(sh "$lint" --root "$root" --all 2>&1) && rc=0 || rc=$?
if printf '%s' "$out" | grep -q 'MISSING  aide-nofile'; then printf 'ok    --all lists missing\n'
else printf 'FAIL  --all lists missing\n'; failed=$((failed + 1)); fi
[ ! -f "$sk/aide-nofile/workflow.txt" ] || { printf 'FAIL  --all created a file\n'; failed=$((failed + 1)); }
[ "$failed" -eq 0 ]
