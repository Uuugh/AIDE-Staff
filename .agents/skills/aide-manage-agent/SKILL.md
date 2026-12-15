---
name: aide-manage-agent
description: "Rules for building, changing, cleaning and testing AIDE agents and their tool stubs, and the scripts lint-agents.sh and stubs.sh. Load it always when you create, change, fix, clean or test an agent or a stub. Also load aide-manage-common. For a skill use aide-manage-skill."
metadata:
  source: local
---

# AIDE manage agent

These are the rules that apply only to agents and their stubs. This skill also uses `aide-manage-common` (start steps, shared build rules, test steps, return format). Load both. The scripts of this skill are `scripts/lint-agents.sh` and `scripts/stubs.sh`.

## Rules

- Load the skill `aide-manage-common` first. It holds the start steps, the build rules, the test steps and the return format. Reason: the two creator agents share one set of rules.
- Create an agent with `sh /workspace/.agents/skills/aide-manage-common/scripts/scaffold.sh agent NAME "DESCRIPTION"`. Keep the agent file thin and point it to skills. Reason: a skill can be shared and an agent file cannot.
- Create the missing stubs of an agent with `sh /workspace/.agents/skills/aide-manage-agent/scripts/stubs.sh NAME` or `stubs.sh --all`. Do not write stub files by hand. Reason: the script gives the same stubs each time.
- Put an agent in `/workspace/.agents/agents/aide-NAME.md`. The four stubs (OpenCode, Claude Code, Codex, Copilot) point to that agent file. `lint-all.sh` fails if an agent file is in any other place. Reason: each tool looks for the file in one known place.
- Make new agents and stubs from the files in `templates/` with `scaffold.sh` and `stubs.sh`. Put a change to the skeleton in the template, not in a script. Reason: the skeleton and the rules then change together in one place (decision D34).
- Put model and permission settings in a stub, not in the agent file. Reason: the agent file is shared by all tools, and the settings are different in each tool.
- Load the skill `aide-bash-script-writing` before you write or change a script. Reason: it gives safe shell practice.
- Put a script in the skill that owns it, in `scripts/`. Reason: each script then has one owner (decision D33).

## Clean

You also clean existing agents and stubs: fix lint findings, remove stale or duplicate rules, and shorten text. Keep each rule that still holds and its reason. Reason: agent files grow over time, and long or repeated text uses context and drifts. Run `lint-agents.sh` on the agent before and after.

## Test

These steps add to the test steps of `aide-manage-common`.

- Run `sh /workspace/.agents/skills/aide-manage-agent/scripts/lint-agents.sh [NAME ...]` for each agent that you made, changed or cleaned. Fix each FAIL. Reason: it checks the name, the description, the `.agents/` paths, the link to AGENTS.md, the four stubs and the handoff in one run.
- Also run `sh /workspace/.agents/skills/aide-manage-common/scripts/lint-common.sh`. Fix each WARN in the files that you changed. Reason: it checks the shared rules (repeated wording, reasons, capital words, sentence length) that lint-agents.sh does not check.
- Put the 2 or 3 test prompts in a scratch file, because an agent has no `evals.json`. Show the prompts to the user or to the calling agent. Give the file path and do not paste the text. Reason: the prompts can be long.
