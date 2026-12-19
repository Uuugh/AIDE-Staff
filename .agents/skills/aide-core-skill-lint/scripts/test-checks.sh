#!/bin/sh
# shellcheck disable=SC2016 # the patterns are literal text of the checked file
# test-checks.sh - bad and good input for the new check scripts. POSIX sh.
set -eu

case ${1:-} in
  '') ;;
  -h | --help) echo "Usage: test-checks.sh   Runs the new check scripts on bad and good fixtures. Exit 0 pass, 1 fail."; exit 0 ;;
  *) echo "test-checks.sh: takes no argument" >&2; exit 2 ;;
esac

HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
C=$HERE/../checks
t=$(mktemp -d)
trap 'rm -rf "$t"' EXIT
bad=0

# expect LABEL WANT_RC CHECK FILE REL: run CHECK on a fixture at ROOT/REL.
expect() {
  label=$1 want=$2 check=$3 file=$4
  rc=0
  out=$(sh "$C/$check.sh" "$file" "$t" 2>&1) || rc=$?
  if [ "$rc" = "$want" ]; then echo "ok   $label"; else echo "FAIL $label (rc=$rc, wanted $want): $out"; bad=1; fi
}

mkdir -p "$t/.agents/agents" "$t/.opencode/agents" "$t/.codex/agents" "$t/.github/agents"
printf -- '---\nname: aide-x\ndescription: d\n---\n# X\n\n## Before you start\n\n## Rules\n\n## Return\n' > "$t/.agents/agents/aide-x.md"
printf -- '---\nname: aide-x\ndescription: d\n---\n# X\n\n## Rules\n\n## Before you start\n\n## Return\n' > "$t/.agents/agents/aide-bad.md"
printf -- '---\ndescription: d\nmode: all\n---\n\nRead and follow `.agents/agents/aide-x.md` before working.\n' > "$t/.opencode/agents/aide-x.md"
printf -- '---\ndescription: d\nmode: boss\n---\n\nRead and follow `.agents/agents/aide-x.md` before working.\n' > "$t/.opencode/agents/aide-bad.md"
printf -- '---\nname: aide-x\ndescription: other\n---\n\nRead and follow `.agents/agents/aide-x.md`.\n' > "$t/.github/agents/aide-x.agent.md"
printf 'name = "aide-x"\ndescription = "d"\ndeveloper_instructions = """\nRead and follow .agents/agents/aide-x.md before working.\n"""\n' > "$t/.codex/agents/aide-x.toml"
mkdir -p "$t/.agents/agents" && printf -- '---\nname: aide-x\ndescription: d\n---\n' >/dev/null
awk 'BEGIN{for(i=0;i<130;i++) print "line"}' > "$t/.agents/agents/aide-x-handoff.md"
awk 'BEGIN{print "x"; for(i=0;i<3;i++) print "line"}' > "$t/.agents/agents/aide-ok-handoff.md"
printf '# R\n\n## License\n\nMIT\n\n## Notes\n' > "$t/README.md"
printf '# R\n\n## Notes\n\n## License\n\nMIT\n' > "$t/README-ok.md"

expect "sections in order" 0 agent/sections "$t/.agents/agents/aide-x.md" 
expect "sections out of order" 1 agent/sections "$t/.agents/agents/aide-bad.md"
expect "handoff under 120 lines" 1 agent/handoff-lines "$t/.agents/agents/aide-x-handoff.md"
expect "handoff short" 0 agent/handoff-lines "$t/.agents/agents/aide-ok-handoff.md"
expect "stub mode all" 0 agent/stub-mode "$t/.opencode/agents/aide-x.md"
expect "stub mode boss" 1 agent/stub-mode "$t/.opencode/agents/aide-bad.md"
expect "stub description differs" 1 agent/stub-copy "$t/.github/agents/aide-x.agent.md"
expect "codex stub copies" 0 agent/stub-copy "$t/.codex/agents/aide-x.toml"
expect "stub points" 0 agent/stub-thin "$t/.codex/agents/aide-x.toml"
expect "license not last" 1 readme/license-last "$t/README.md"
expect "license last" 0 readme/license-last "$t/README-ok.md"
printf 'cmd_send() {\n  echo hi\n}\n' > "$t/board-ok.sh"
printf 'cmd_send() {\n  draft=x\n  scan_secrets "$draft"\n}\nrm -f "$BOARD/x/read/a.msg"\n' > "$t/board-bad.sh"
printf 'cmd_send() {\n  draft=x\n  scan_secrets "$draft"\n}\n' > "$t/board-scan.sh"
expect "board does not delete a read message" 1 board/no-delete "$t/board-bad.sh"
expect "board send scans the draft" 0 board/secret-scan "$t/board-scan.sh"
expect "board send without scan" 1 board/secret-scan "$t/board-ok.sh"
printf 'has_secret() { :; }\nrefuse_secret a\n' > "$t/lib-bad.sh"
expect "librarian refuses too few inputs" 1 librarian/secret-scan "$t/lib-bad.sh"
printf 'trap "exit 130" INT TERM HUP\n' > "$t/todo-bad.sh"
expect "todo traps incomplete" 1 todo/traps "$t/todo-bad.sh"
printf 'checks --for x\nprintf '"'"'FAIL %%s %%s: %%s'"'"' x\n' > "$t/lint-ok.sh"
expect "lint asks requirements" 0 lint/uses-requirements "$t/lint-ok.sh"
expect "lint fail lines carry the id" 0 lint/fail-ids "$t/lint-ok.sh"
echo "" >/dev/null
mkdir -p "$t/.agents/skills/aide-x/scripts" "$t/.agents/skills/aide-manager-skill-build-x"
printf '#!/bin/bash\necho hi\n' > "$t/.agents/skills/aide-x/scripts/bash.sh"
printf '#!/bin/sh\n[[ -n x ]] && echo y\n' > "$t/.agents/skills/aide-x/scripts/dbl.sh"
printf '#!/bin/sh\necho ok\n' > "$t/.agents/skills/aide-x/scripts/good.sh"
expect "skill script not bash" 1 skill-script/posix "$t/.agents/skills/aide-x/scripts/bash.sh"
expect "skill script double bracket" 1 skill-script/posix "$t/.agents/skills/aide-x/scripts/dbl.sh"
expect "skill script posix" 0 skill-script/posix "$t/.agents/skills/aide-x/scripts/good.sh"
printf -- '---\nname: aide-manager-skill-build-x\ndescription: d\n---\n' > "$t/.agents/skills/aide-manager-skill-build-x/SKILL.md"
expect "build skill without workflow.txt" 1 skill/build-workflow "$t/.agents/skills/aide-manager-skill-build-x/SKILL.md"
mkdir -p "$t/.agents/skills/aide-core/scripts" && printf 'git -C "$5" commit -qam x\n' > "$t/.agents/skills/aide-core/scripts/commit.sh"
expect "commit without approved commits" 1 commit/gate "$t/.agents/skills/aide-core/scripts/commit.sh" 
exit "$bad"
