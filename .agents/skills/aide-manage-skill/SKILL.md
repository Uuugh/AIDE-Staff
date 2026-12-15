---
name: aide-manage-skill
description: "Rules for building, changing, cleaning and testing AIDE skills, and the linter lint-skills.sh. Load it always when you create, change, fix, clean or test a skill, or a script that a skill uses. Also load aide-manage-common. For an agent use aide-manage-agent."
metadata:
  source: local
---

# AIDE manage skill

These are the rules that apply only to skills. This skill also uses `aide-manage-common` (start steps, shared build rules, test steps, return format). Load both. The linter of this skill is `scripts/lint-skills.sh`.

## Rules

- Load the skill `aide-manage-common` first. It holds the start steps, the build rules, the test steps and the return format. Reason: the two creator agents share one set of rules.
- Create a skill with `sh /workspace/.agents/skills/aide-manage-common/scripts/scaffold.sh skill NAME "DESCRIPTION"`. Write the description with firm wording and test prompts in `evals/evals.json`. Reason: models often do not load a skill.
- Make a new skill from `templates/SKILL.md` with `scaffold.sh`, and make each change to the skeleton in that template, not in the script. Reason: the skeleton and these rules change together in the skill that owns them (decision D34).
- Load the skill `aide-bash-script-writing` before you write or change a script. Reason: it gives safe shell practice.
- Put a skill in `/workspace/.agents/skills/aide-NAME/SKILL.md`. Reason: each tool looks for the file in one known place.
- Write the skill description so that it says what the skill does and when to use it. Name the situations that must trigger it. Models often do not load a skill, so write the description with firm wording.
- Keep SKILL.md under 500 lines. Put long material in `references/` and say when to read it. Reason: a long file uses context that the task needs.
- Put a script in the skill that owns it, in `scripts/`. Reason: each script then has one owner (decision D33).

## Clean

You also clean existing skills: fix lint findings, remove duplicate or stale rules, and shorten text. Keep each rule that still holds and its reason. Reason: skills grow over time, and long or repeated text uses context and drifts. Run `lint-skills.sh` on the skill before and after.

## Test

These steps add to the test steps of `aide-manage-common`.

- Run `sh /workspace/.agents/skills/aide-manage-skill/scripts/lint-skills.sh [NAME ...]` for each skill that you made, changed or cleaned. Fix each FAIL. Reason: it checks the name, the description, the length, the markers, the `references/` files and the scripts in one run.
- Also run `sh /workspace/.agents/skills/aide-manage-common/scripts/lint-common.sh`. Fix each WARN in the files that you changed. Reason: it checks the shared rules (repeated wording, reasons, capital words, sentence length) that lint-skills.sh does not check.
- Put the 2 or 3 test prompts in `evals/evals.json`. The schema is in the file schemas.md in the `references` folder of the skill `anthropic-skill-creator`. Show the prompts to the user or to the calling agent.
