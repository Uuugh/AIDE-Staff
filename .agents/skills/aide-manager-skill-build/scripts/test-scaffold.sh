#!/bin/sh
# test-scaffold.sh - tests of scaffold.sh in a scratch folder, with bad input. POSIX sh.
# Exit codes: 0 all pass, 1 a test failed, 2 usage error.
set -eu

case ${1:-} in
  '') ;;
  -h | --help) echo "Usage: test-scaffold.sh   Run the tests of scaffold.sh. Exit 0 pass, 1 fail, 2 usage error."; exit 0 ;;
  *) echo "test-scaffold.sh: takes no argument" >&2; exit 2 ;;
esac

HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
t=$(mktemp -d)
trap 'rm -rf "$t"' EXIT
mkdir -p "$t/.agents/skills" "$t/.agents/agents"
bad=0

# expect LABEL RC PATTERN ARGS...
expect() {
  label=$1 want=$2 pat=$3
  shift 3
  rc=0
  out=$(sh "$HERE/scaffold.sh" --root "$t" "$@" 2>&1) || rc=$?
  if [ "$rc" = "$want" ] && printf '%s\n' "$out" | grep -q -- "$pat"; then echo "ok   $label"
  else echo "FAIL $label (rc=$rc, wanted $want and '$pat'): $out"; bad=1; fi
}

expect "help" 0 'Usage' --help
expect "no arguments" 2 'Usage' 
expect "unknown kind" 2 'Usage' frob aide-a d
expect "skill without description" 2 'Usage' skill aide-a
expect "bad name (capital)" 2 'aide-' skill Bad d
expect "bad name (no prefix)" 2 'aide-' skill foo d
expect "bad name (double hyphen)" 2 'aide-' skill aide--a d
expect "bad name (leading hyphen)" 2 'aide-' skill -aide-a d
expect "bad name (two words in addon level)" 2 'aide-' skill aide-core-skill-two-words-x d
expect "bad name (agent with two words)" 2 'aide-' agent aide-a-b d
expect "bad name (agent no prefix)" 2 'aide-' agent foo d
expect "good name (skill with addon and tool)" 0 'created' skill aide-core-skill-x-y d
expect "bad mode" 2 'mode' --mode zz agent aide-a d
expect "skill" 0 'created: .*/aide-a/SKILL.md' skill aide-a "Use when a test needs it"
expect "skill is never overwritten" 1 'already exists' skill aide-a d
if grep -q '^name: aide-a$' "$t/.agents/skills/aide-a/SKILL.md"; then echo "ok   skill file content"
else echo "FAIL skill file content"; bad=1; fi
if grep -q '^Workflow of aide-a\. Source: ' "$t/.agents/skills/aide-a/workflow.txt"; then echo "ok   skill stub workflow.txt"
else echo "FAIL skill stub workflow.txt"; bad=1; fi
expect "agent" 0 'created=4' agent aide-b "Test agent"
for f in .agents/agents/aide-b.md .opencode/agents/aide-b.md .claude/agents/aide-b.md .codex/agents/aide-b.toml .github/agents/aide-b.agent.md; do
  [ -s "$t/$f" ] || { echo "FAIL missing $f"; bad=1; }
done
if grep -q "$t" "$t/.agents/agents/aide-b.md"; then echo "FAIL the agent file holds an absolute path"; bad=1; else echo "ok   no absolute path in the agent file"; fi
expect "agent is never overwritten" 1 'already exists' agent aide-b d

[ "$bad" = 0 ] && echo "all scaffold tests pass"
exit "$bad"
