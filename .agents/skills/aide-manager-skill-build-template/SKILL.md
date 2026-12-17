---
name: aide-manager-skill-build-template
description: "Use when the user asks to create, build, change or fix an AIDE template: a research report, docs, handoff or a new kind of document. Load aide-manager-skill-build first. Holds what differs for document templates."
metadata:
  source: local
---

# Build a template

Load `aide-manager-skill-build` first. This level holds only what differs for document templates. The skill template belongs to `-build-skill`, and the agent and stub templates to `-build-agent`.

## Steps

1. List the templates: `sh /workspace/.agents/skills/aide-core/scripts/components.sh`. If it lists none, run `ls` on `aide-core/templates`.
2. Ask for the kind of document, who reads it, and the required sections.
3. Ask which fields a script fills (double-brace uppercase names) and which a person fills (`TODO:` lines). See the Reports section of `aide-core/SKILL.md` and `report.sh --help`.
4. Build the template in the skill that owns it. Research reports go in `aide-core/templates/NAME.md`.
5. Write each `## ` heading as a required section, because `report.sh lint` reads them.
6. Test it: put an empty `ledger.tsv` in a scratch run folder. Run `report.sh new --template NAME --dir RUN --title T`, then `report.sh lint RUN/report.md --template NAME`.
7. Show the output, then remove the scratch folder.

## Rules

- Extend or change an existing template instead of a second one for the same kind. Reason: two templates for one kind of document drift apart.

## Workflow file

`workflow.txt` in this folder holds the steps of this kind of task.

1. At the start, send workflow.txt unchanged: `todo.sh load TASK --file /workspace/.agents/skills/aide-manager-skill-build-template/workflow.txt`. Reason: the script then compares against the real source file.

