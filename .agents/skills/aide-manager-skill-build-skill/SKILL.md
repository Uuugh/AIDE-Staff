---
name: aide-manager-skill-build-skill
description: "Use when the user asks to create, build, change, fix, clean or test an AIDE skill or a script of a skill. Load aide-manager-skill-build first. Holds what differs for skills, the skill template and the skill linters."
metadata:
  source: local
---

# Build a skill

Load `aide-manager-skill-build` first. This level holds only what differs for skills.

## Steps

1. Ask for the name, what the skill does, when it must trigger, and the limits.
2. Run `sh /workspace/.agents/skills/aide-manager-skill-build/scripts/scaffold.sh skill NAME "DESCRIPTION"`. It uses `templates/SKILL.md` of this folder.

## Rules

- Put a skill in `/workspace/.agents/skills/aide-NAME/SKILL.md`. Reason: each tool looks for the file in one known place.
- Write a description that says what the skill does and names the situations that must trigger it, with firm wording. Reason: models often do not load a skill.
- Keep SKILL.md under 500 lines. Put long material in `references/` and say when to read it. Reason: a long file uses context that the task needs.
- For one skill, run `sh /workspace/.agents/skills/aide-manager-skill-build-skill/scripts/lint-skills.sh NAME`. Reason: it gives a fast result before the full run.

## Workflow file

`workflow.txt` in this folder holds the steps of this kind of task.

1. At the start, send workflow.txt unchanged: `todo.sh load TASK --file /workspace/.agents/skills/aide-manager-skill-build-skill/workflow.txt`. Reason: the script then compares against the real source file.

