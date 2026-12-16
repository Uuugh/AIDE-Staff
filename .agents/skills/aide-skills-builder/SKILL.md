---
name: aide-skills-builder
description: "Use when the user asks to create, build, change or fix an AIDE skill. Gives the procedure: read the skill requirements, ask the user, build with scaffold.sh, lint, test."
metadata:
  source: local
---

# Skills builder

Procedure for skill work. It holds no rules. Get them from `requirements.sh` at run time.

## Steps

1. Run `sh /workspace/.agents/skills/aide-requirements/scripts/requirements.sh list --for skill`. Read all of it before you build.
2. Ask questions one at a time: build each with `aide-core/scripts/ask.sh`, send it with the question tool.
3. Ask for the name, what the skill does, when it triggers, and the limits.
4. Do not build on a guess. Ask again.
5. Build with `sh /workspace/.agents/skills/aide-manage-common/scripts/scaffold.sh skill NAME "DESCRIPTION"`. Fill only the TODO-AIDE fields of the template.
6. Add `evals/evals.json` with 2 or 3 test prompts.
7. Run `sh /workspace/.agents/skills/aide-manage-common/scripts/lint-all.sh`. Fix every FAIL. Fix each WARN on the new files.
8. Test the skill. Run its eval prompts if you can. Otherwise say that they were not run.
9. For a new rule, use `requirements.sh add`, then `requirements.sh check`.
10. Return as `aide-manage-common` says.

## Rules

- Read and write rules only with `requirements.sh`. Reason: the script owns the rules file.
- Do not write a skeleton by hand. Reason: the script and template give the same result each time.
- Do not change a skill that the user did not name. Reason: the user must be able to trust each change.
- For a change to an existing skill, lint before and after. Reason: it shows that the change added no FAIL.
