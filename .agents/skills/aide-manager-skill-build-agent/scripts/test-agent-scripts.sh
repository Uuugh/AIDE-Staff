#!/bin/sh
# test-agent-scripts.sh - tests of stubs.sh and lint-agents.sh in a scratch folder, with bad input. POSIX sh.
# Exit codes: 0 all pass, 1 a test failed, 2 usage error.
set -eu

case ${1:-} in
  '') ;;
  -h | --help) echo "Usage: test-agent-scripts.sh   Run the tests of stubs.sh and lint-agents.sh. Exit 0 pass, 1 fail, 2 usage error."; exit 0 ;;
  *) echo "test-agent-scripts.sh: takes no argument" >&2; exit 2 ;;
esac

HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
SCAFFOLD=$HERE/../../aide-manager-skill-build/scripts/scaffold.sh
t=$(mktemp -d)
trap 'rm -rf "$t"' EXIT
mkdir -p "$t/.agents/skills/aide-assistant" "$t/.agents/agents"
echo '# core' > "$t/.agents/skills/aide-assistant/SKILL.md"
echo '# agents' > "$t/AGENTS.md"
bad=0

# expect LABEL RC PATTERN SCRIPT ARGS...
expect() {
  label=$1 want=$2 pat=$3 script=$4
  shift 4
  rc=0
  out=$(sh "$HERE/$script" --root "$t" "$@" 2>&1) || rc=$?
  if [ "$rc" = "$want" ] && printf '%s\n' "$out" | grep -q -- "$pat"; then echo "ok   $label"
  else echo "FAIL $label (rc=$rc, wanted $want and '$pat'): $out"; bad=1; fi
}

sh "$SCAFFOLD" --root "$t" agent aide-t "Test agent" >/dev/null
expect "stubs help" 0 'Usage' stubs.sh --help
expect "stubs without a name" 2 'Usage' stubs.sh
expect "stubs bad mode" 2 'mode must be' stubs.sh --mode zz aide-t
expect "stubs missing agent file" 1 'agent file not found' stubs.sh aide-nope
expect "stubs check: all there" 0 'missing=0' stubs.sh --check aide-t
rm "$t/.claude/agents/aide-t.md"
expect "stubs check: one missing" 1 'missing=1' stubs.sh --check aide-t
[ ! -e "$t/.claude/agents/aide-t.md" ] || { echo "FAIL --check wrote a file"; bad=1; }
echo mine > "$t/.codex/agents/aide-t.toml"
expect "stubs create the missing one" 0 'created=1' stubs.sh aide-t
if [ "$(cat "$t/.codex/agents/aide-t.toml")" = mine ]; then echo "ok   a stub that exists is kept"
else echo "FAIL a stub was changed"; bad=1; fi

expect "lint help" 0 'Usage' lint-agents.sh --help
expect "lint a missing agent" 1 'FAIL' lint-agents.sh aide-nope
expect "lint unknown option" 2 'Usage' lint-agents.sh --zap
printf -- '---\nname: aide-other\ndescription: d\n---\nRead AGENTS.md. You are a subagent.\n## Before you start\n## Rules\n## Return\n' > "$t/.agents/agents/aide-t.md"
expect "lint: name differs from the file" 1 'FAIL' lint-agents.sh aide-t

# The wording of the manager: it never runs commit.sh --approved, step_gate, judge or close (R259).
CHECK=$HERE/../../aide-core-skill-lint/checks/agent/manager-approval.sh
m=$t/.agents/agents/aide-manager.md
# shellcheck disable=SC2016 # the backticks are text
printf 'You are a subagent.\n- Never run `commit.sh --approved`, `step_gate`, `judge` or `close`.\n' > "$m"
if sh "$CHECK" "$m" "$t" >/dev/null 2>&1; then echo "ok   manager wording passes"; else echo "FAIL manager wording"; bad=1; fi
# shellcheck disable=SC2016
printf 'You are a subagent.\n- Never run `commit.sh --approved`.\n' > "$m"
if sh "$CHECK" "$m" "$t" >/dev/null 2>&1; then echo "FAIL a missing step_gate wording passed"; bad=1; else echo "ok   missing step_gate wording fails"; fi
printf 'You are a subagent.\n' > "$m"
if sh "$CHECK" "$m" "$t" >/dev/null 2>&1; then echo "FAIL no wording passed"; bad=1; else echo "ok   no wording fails"; fi
office=$(CDPATH='' cd -- "$HERE/../../../.." && pwd)
if sh "$CHECK" "$office/.agents/agents/aide-manager.md" "$office" >/dev/null 2>&1; then echo "ok   the real agent file passes"; else echo "FAIL the real agent file"; bad=1; fi

[ "$bad" = 0 ] && echo "all agent script tests pass"
exit "$bad"
