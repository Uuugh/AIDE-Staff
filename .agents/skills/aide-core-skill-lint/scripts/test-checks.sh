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
mkdir -p "$t/.agents/skills/aide-core/scripts" && printf 'git -C "$5" commit -qam x\n' > "$t/.agents/skills/aide-core/scripts/commit.sh"
expect "commit without approved commits" 1 commit/gate "$t/.agents/skills/aide-core/scripts/commit.sh" 

# expect_out LABEL CHECK FILE: a REVIEW check prints a line and still passes (rc 0).
# expect_quiet LABEL CHECK FILE: no line, rc 0.
expect_out() {
  rc=0; out=$(sh "$C/$2.sh" "$3" "$t" 2>&1) || rc=$?
  if [ "$rc" = 0 ] && [ -n "$out" ]; then echo "ok   $1"; else echo "FAIL $1 (rc=$rc, out=$out)"; bad=1; fi
}
# Run a check that must pass silently: the test passes only when the check exits 0 and prints nothing.
expect_quiet() {
  rc=0; out=$(sh "$C/$2.sh" "$3" "$t" 2>&1) || rc=$?
  if [ "$rc" = 0 ] && [ -z "$out" ]; then echo "ok   $1"; else echo "FAIL $1 (rc=$rc, out=$out)"; bad=1; fi
}
mkdir -p "$t/.agents/skills/aide-one" "$t/.agents/skills/aide-two"
printf -- '---\nname: aide-one\ndescription: d\n---\n# One\n\nKeep 40 lines or fewer.\n' > "$t/.agents/skills/aide-one/SKILL.md"
printf -- '---\nname: aide-two\ndescription: d\n---\n# Two\n\nKeep 40 lines or fewer.\n' > "$t/.agents/skills/aide-two/SKILL.md"
mkdir -p "$t/.agents/skills/aide-three" && printf -- '---\nname: aide-three\ndescription: d\n---\n# Three\n\nKeep 7 bullets.\n' > "$t/.agents/skills/aide-three/SKILL.md"
printf -- '---\nname: aide-d88-exc\ndescription: d\n---\n# E\n\nDo it yourself unless it is small.\n' > "$t/.agents/skills/aide-two/exc.md"
printf -- '# E\n\nDo it yourself when it is small.\n' > "$t/.agents/skills/aide-two/plain.md"
printf -- '# H\n\nThe old app was changed to read the file.\n' > "$t/.agents/skills/aide-two/hist.md"
printf -- '# H\n\nThe app reads the file.\n' > "$t/.agents/skills/aide-two/now.md"
expect_out "exception word is a review line" document/exception "$t/.agents/skills/aide-two/exc.md"
expect_quiet "no exception word, no review line" document/exception "$t/.agents/skills/aide-two/plain.md"
expect_out "history wording is a review line" document/history "$t/.agents/skills/aide-two/hist.md"
expect_quiet "present wording, no review line" document/history "$t/.agents/skills/aide-two/now.md"
printf -- '# C\n\nWrite the date as YYYY-MM-DD in a reply.\n' > "$t/.agents/skills/aide-two/caps-ok.md"
printf -- '# C\n\nPLEASE write the date in a reply.\n' > "$t/.agents/skills/aide-two/caps-bad.md"
expect "format token YYYY passes the caps check" 0 document/caps "$t/.agents/skills/aide-two/caps-ok.md"
expect "capital word PLEASE fails the caps check" 1 document/caps "$t/.agents/skills/aide-two/caps-bad.md"
expect_out "value 40 lines in two files is a review line" document/value-once "$t/.agents/skills/aide-one/SKILL.md"
expect_quiet "value 7 bullets in one file, no review line" document/value-once "$t/.agents/skills/aide-three/SKILL.md"
printf -- '---\nname: aide-d88-good\ndescription: d\n---\n# G\n\n## Before you start\n\nLoad `aide-one`.\n\n## Rules\n\n- Work in small steps. Reason: small changes are checked.\n\n## Return\n\nReply in 9 lines.\n' > "$t/.agents/agents/aide-d88-good.md"
printf -- '---\nname: aide-d88-bad\ndescription: d\n---\n# B\n\n## Rules\n\n- Load aide-one first. Reason: the skill holds it.\n- Never run `commit.sh --approved`. Reason: the approver must not approve its own work.\n\n## Return\n' > "$t/.agents/agents/aide-d88-bad.md"
expect "rule that names no skill or script" 0 agent/rule-scope "$t/.agents/agents/aide-d88-good.md"
expect "rule that names a skill and a script" 1 agent/rule-scope "$t/.agents/agents/aide-d88-bad.md"
awk 'BEGIN{print "---"; print "name: aide-d88-long"; print "description: d"; print "---"; print "# L"; for(i=0;i<40;i++) print "line"}' > "$t/.agents/agents/aide-d88-long.md"
awk 'BEGIN{print "---"; print "name: aide-d88-ok"; print "description: d"; print "---"; for(i=0;i<30;i++) print "line"}' > "$t/.agents/agents/aide-d88-ok.md"
expect "agent file of 45 lines fails" 1 agent/size "$t/.agents/agents/aide-d88-long.md"
expect "agent file of 34 lines passes" 0 agent/size "$t/.agents/agents/aide-d88-ok.md"
mkdir -p "$t/.agents/skills/aide-assistant-skill-conversation" "$t/.agents/skills/aide-other"
printf -- '---\nname: aide-assistant-skill-conversation\ndescription: d\n---\n# C\n\n14. Simple technical English.\n' > "$t/.agents/skills/aide-assistant-skill-conversation/SKILL.md"
printf -- '---\nname: aide-assistant-skill-conversation\ndescription: d\n---\n# C\n\n14. Write in Simplified Technical English, ASD-STE100, in the active voice.\n' > "$t/conv-ok.md"
printf -- '---\nname: aide-other\ndescription: d\n---\n# O\n' > "$t/.agents/skills/aide-other/SKILL.md"
expect "conversation skill without ASD-STE100 fails" 1 skill/conversation-ste "$t/.agents/skills/aide-assistant-skill-conversation/SKILL.md"
cp "$t/conv-ok.md" "$t/.agents/skills/aide-assistant-skill-conversation/SKILL.md"
expect "conversation skill with ASD-STE100 passes" 0 skill/conversation-ste "$t/.agents/skills/aide-assistant-skill-conversation/SKILL.md"
expect "other skill is not applicable" 3 skill/conversation-ste "$t/.agents/skills/aide-other/SKILL.md"
# Comments on functions and classes (R256).
mkdir -p "$t/.agents/skills/aide-x/scripts"
S=$t/.agents/skills/aide-x/scripts
printf '#!/bin/sh\n# Say hi.\nhi() {\n  echo hi\n}\none() { :; } # one line\n' > "$S/c-good.sh"
printf '#!/bin/sh\nhi() {\n  echo hi\n}\n\n# gap\n\nlate() { :; }\n' > "$S/c-bad.sh"
printf '# Say hi.\ndef hi():\n    return 1\n\ndef doc():\n    """Say doc."""\n    return 2\n\nclass A:\n    "Holds A."\n\n# Wrapped.\n@deco\ndef w(a,\n      b):\n    # inside\n    return a\n\ndef one(): return 1  # one line\n' > "$S/c-good.py"
printf 'def hi():\n    return 1\n\nclass A:\n    x = 1\n\ndef one(): return 1\n' > "$S/c-bad.py"
printf 'def hi():\n    return 1\n' > "$S/test_c.py"
expect "shell functions with comments" 0 tool-comments/sh-comments "$S/c-good.sh"
expect "shell function without comment" 1 tool-comments/sh-comments "$S/c-bad.sh"
expect "shell check ignores a py file" 3 tool-comments/sh-comments "$S/c-good.py"
expect "python defs with comments" 0 tool-comments/py-comments "$S/c-good.py"
expect "python def and class without comment" 1 tool-comments/py-comments "$S/c-bad.py"
expect "python check ignores a sh file" 3 tool-comments/py-comments "$S/c-good.sh"
expect "python check skips test_ files" 3 tool-comments/py-comments "$S/test_c.py"
# A shebang line is not a comment: the def or function under it still needs one.
printf '#!/usr/bin/env python3\ndef hi():\n    return 1\n' > "$S/d-bad.py"
printf '#!/bin/sh\nhi() {\n  echo hi\n}\n' > "$S/d-bad.sh"
expect "python def under a shebang without comment" 1 tool-comments/py-comments "$S/d-bad.py"
expect "shell function under a shebang without comment" 1 tool-comments/sh-comments "$S/d-bad.sh"
# JavaScript functions and methods (R256).
mkdir -p "$t/.agents/plugins/p"
printf '// Say hi.\nfunction hi() {\n  return 1;\n}\n\n// Async one.\nexport async function go() {}\nexport default {\n  // A method.\n  async setup(ctx) {\n    if (ctx) {\n      return 1;\n    }\n  },\n};\nconst f = () => 1; // arrow, not checked\n' > "$t/.agents/plugins/p/good.js"
printf 'function hi() {\n  return 1;\n}\n\nexport default {\n  async setup(ctx) {\n    return 1;\n  },\n};\n' > "$t/.agents/plugins/p/bad.js"
expect "js functions with comments" 0 tool-comments/js-comments "$t/.agents/plugins/p/good.js"
expect "js function and method without comment" 1 tool-comments/js-comments "$t/.agents/plugins/p/bad.js"
expect "js check ignores a py file" 3 tool-comments/js-comments "$S/c-good.py"

# Names (R262): underscores and camel case in a word; hyphen only between levels.
for n in checkJobs dart_flutter; do
  mkdir -p "$t/.agents/skills/aide-$n"
  printf -- '---\nname: aide-%s\ndescription: d\n---\n# N\n' "$n" > "$t/.agents/skills/aide-$n/SKILL.md"
  expect "name aide-$n pattern" 0 skill/name-pattern "$t/.agents/skills/aide-$n/SKILL.md"
  expect "name aide-$n levels" 0 skill/name-levels "$t/.agents/skills/aide-$n/SKILL.md"
done
mkdir -p "$t/.agents/skills/aide-core-skill-checkJobs_x"
printf -- '---\nname: aide-core-skill-checkJobs_x\ndescription: d\n---\n# N\n' > "$t/.agents/skills/aide-core-skill-checkJobs_x/SKILL.md"
expect "name with skill levels and camel case" 0 skill/name-levels "$t/.agents/skills/aide-core-skill-checkJobs_x/SKILL.md"
for n in aide-a__b aide-_a aide-a_ aide-a-_b aide-a_-b aide-a--b; do
  mkdir -p "$t/.agents/skills/$n"
  printf -- '---\nname: %s\ndescription: d\n---\n# N\n' "$n" > "$t/.agents/skills/$n/SKILL.md"
  expect "bad name $n pattern" 1 skill/name-pattern "$t/.agents/skills/$n/SKILL.md"
done
mkdir -p "$t/.agents/skills/aide-dart-flutter"
printf -- '---\nname: aide-dart-flutter\ndescription: d\n---\n# N\n' > "$t/.agents/skills/aide-dart-flutter/SKILL.md"
expect "hyphen inside a word fails levels" 1 skill/name-levels "$t/.agents/skills/aide-dart-flutter/SKILL.md"
for n in dart_flutter checkJobs; do
  printf -- '---\nname: aide-%s\ndescription: d\n---\n' "$n" > "$t/.agents/agents/aide-$n.md"
  expect "agent aide-$n levels" 0 agent/name-levels "$t/.agents/agents/aide-$n.md"
  expect "agent aide-$n name" 0 agent/name "$t/.agents/agents/aide-$n.md"
done
printf -- '---\nname: aide-a__b\ndescription: d\n---\n' > "$t/.agents/agents/aide-a__b.md"
expect "agent double underscore" 1 agent/name-levels "$t/.agents/agents/aide-a__b.md"
printf -- '---\nname: aide-_a\ndescription: d\n---\n' > "$t/.agents/agents/aide-_a.md"
expect "agent leading underscore" 1 agent/name-levels "$t/.agents/agents/aide-_a.md"
printf -- '---\nname: aide-a-b\ndescription: d\n---\n' > "$t/.agents/agents/aide-a-b.md"
expect "agent hyphen inside a word" 1 agent/name-levels "$t/.agents/agents/aide-a-b.md"
exit "$bad"
