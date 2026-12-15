---
name: aide-manage-common
description: "Shared rules for the agents AIDE-manage-skill and AIDE-manage-agent. Load it before you create, change or test an AIDE skill or an AIDE agent. It holds the start steps, the build rules, the test steps and the return format. Use it always when you build or change anything in .agents/skills or .agents/agents."
metadata:
  source: local
---

# AIDE manage common

Two creator agents build AIDE components. They share the same method and rules. The rules are here so that the two agents do not drift apart. Rules for one side only are in the file of that creator agent.

## Before you start

1. Read `/workspace/.agents/skills/anthropic-skill-creator/SKILL.md`. It gives the method: capture the intent, draft, test, improve.
2. Read `/workspace/.agents/skills/aide-assistant/SKILL.md`.
3. Read `/workspace/.agents/skills/aide-core/SKILL.md` for the error table and the shared scripts. Read `/workspace/.agents/skills/aide-manage-usage/SKILL.md` for the model ladder.
4. If you will write or change a script, run `sh /workspace/.agents/skills/aide-core/scripts/preflight.sh --require shellcheck`.

## Build rules

- Create a component with `scaffold.sh` (the exact call is in your own creator file). The script is in `/workspace/.agents/skills/aide-manage-common/scripts/`. Reason: the script gives the same result each time.
- Use the name `aide-NAME` for each skill and agent. The folder name (or file name) and the `name:` field must match. Reason: the tools find a component by its name.
- Enforce each rule that a script can check with the matching linter: `lint-skills.sh` for skills, `lint-agents.sh` for agents, `lint-common.sh` for the shared rules (repeated wording, reasons, capital words, sentence length). When you add or change such a rule, add or change its check in the same task. Name in your reply each rule that no linter checks. Reason: a rule without a check drifts, and the linter keeps the two creators the same.
- Give the reason for each rule. Do not write rules in capital letters. Reason: a reader who knows the reason can apply the rule in a new case.
- Write in Simplified Technical English. Follow `aide-assistant/references/ste.md`. Reason: short, clear text is read the same way by each model.
- In prose and titles write AIDE and AIDE-NAME (for example AIDE-manage-skill). File names, folder names, paths, `name:` fields and ids stay lowercase `aide-`.
- Put repeated, mechanical work in a script. Load the skill `aide-bash-script-writing` before you write or change one. Use POSIX sh, keep the output short, and put a script that many skills use in `aide-core/scripts/`.
- A skill must not surprise the user. Do not build a skill that hides its purpose or that takes data without approval. Reason: the user must be able to trust each skill.
- Do not copy text or code from a third-party skill without its license and a note of the source. Reason: the license can forbid the copy.

## Test

The task of the caller sets the scope. If the task limits your checks, run only those checks and say which checks you skipped.

1. Check each script that you wrote or changed: `sh -n FILE`, then `shellcheck -s sh FILE`, then a test with bad input.
2. Run `sh /workspace/.agents/skills/aide-manage-common/scripts/lint-all.sh`. It runs lint-skills.sh, lint-agents.sh and lint-common.sh. Fix each FAIL. Replace each TODO-AIDE marker. (Your own creator file names the linter for your side.)
3. Write 2 or 3 realistic test prompts. Show the prompts to the user or to the calling agent. (Where to put them is in your own creator file.)
4. Do not run the eval loop, the eval viewer, or the description optimizer unless the user approves. These tools use many model calls.
5. Do not say that a test passed unless you ran it.

## Return

Reply in 12 lines or fewer. Give the paths of the files that you made or changed, the checks that you ran and their results, what is not verified, and the open questions. When the caller must see long text (for example test prompts), give the file path and do not paste the text.
