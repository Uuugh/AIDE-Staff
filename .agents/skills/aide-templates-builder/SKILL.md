---
name: aide-templates-builder
description: "Use when the user asks to create, build, change or fix an AIDE template: a research report, docs, handoff or a new kind of document. Gives the procedure: list templates, read the rules, ask the user, build the template, test with report.sh. Agent and skill templates stay with their own builders."
metadata:
  source: local
---

# Templates builder

Procedure for document templates in AIDE: research report, docs, handoff and new kinds. It holds no rules. Get them from `requirements.sh` at run time. The agent templates belong to `aide-manage-agent`. The skill template belongs to `aide-manage-skill`. Change those with their own builders.

## Steps

1. List the existing templates first. Run `sh /workspace/.agents/skills/aide-core/scripts/components.sh`. If it lists none, run `ls` on `aide-core/templates`, `aide-manage-skill/templates` and `aide-manage-agent/templates`.
2. Never duplicate a template. Extend or change the existing one.
3. Read the rules: `requirements.sh list --for skill`, in `aide-requirements/scripts`. Never open `requirements.tsv`.
4. Put one question to the user at a time. Make its input with `ask.sh` in `aide-core/scripts`, then use the question tool.
5. Ask for the kind of document, who reads it, and the required sections.
6. Ask which fields a script fills (double-brace uppercase names) and which fields a person fills (`TODO:` lines).
7. Build the template in the skill folder that owns it. Research reports go in `aide-core/templates/NAME.md`.
8. Write each `## ` heading as a required section. `report.sh lint` reads these headings from the template.
9. Use double-brace uppercase names for script fields and `TODO:` lines for human fields. See the Reports section of `aide-core/SKILL.md` and `report.sh --help`.
10. Test the template. Put an empty `ledger.tsv` in the run folder. Run `report.sh new --template NAME --dir RUN --title T` into a throwaway run folder in the scratchpad.
11. Run `report.sh lint RUN/report.md --template NAME`. Show the output. Remove the throwaway.
12. Run `sh /workspace/.agents/skills/aide-manage-common/scripts/lint-all.sh`. Fix every FAIL.
13. For a new rule, run `requirements.sh add` with a reason, then `requirements.sh check`.
14. Return as `aide-manage-common` says.

## Rules

- Do not build a template that exists. Reason: two templates for one kind of document drift apart.
- Do not change an agent or skill template here. Reason: the skeleton and its rules change together in the builder that owns them.
- Use only `requirements.sh` for rules. Reason: the script keeps the file format valid.
- Do not leave a throwaway run folder behind. Reason: test files in the repo look like real work.
