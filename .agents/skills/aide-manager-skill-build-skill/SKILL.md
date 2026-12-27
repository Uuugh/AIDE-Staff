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
2. Run `sh .agents/skills/aide-manager-skill-build/scripts/scaffold.sh skill NAME "DESCRIPTION"`. It uses `templates/SKILL.md` of this folder. It also writes a stub `workflow.txt` from the template of `aide-manager-skill-workflow`.
3. Fill the stub `workflow.txt` of the new skill with the steps it adds, or delete the stub when it adds none: the skill then follows its parents. The hierarchy, the number format and the scripts `workflow-lint.sh` and `workflow-tree.sh` are in `aide-manager-skill-workflow`. Run `workflow-lint.sh NAME` from that folder. Reason: R261 (D177).

## Rules

- Put a skill in `.agents/skills/aide-NAME/SKILL.md`. Reason: each tool looks for the file in one known place.
- Write a description that says what the skill does and names the situations that must trigger it, with firm wording. Reason: models often do not load a skill.
- Keep SKILL.md under 500 lines. Put long material in `references/` and say when to read it. Reason: a long file uses context that the task needs.
- A step of a workflow that needs another skill dispatches a job (D112). It does not load that skill. Reason: the called work gets its own steps and evidence.
- For one skill, run `sh .agents/skills/aide-manager-skill-build-skill/scripts/lint-skills.sh NAME`. Reason: it gives a fast result before the full run.
- Comment every function, class and block of a script of a skill in plain words (R256). Reason: the owner does not read code (D130).
