---
name: aide-manager-skill-build
description: "Use always at the build step of an AIDE skill, agent or template, before the level for that kind. Holds the shared start steps, build rules, tests, return format and scaffold.sh. Load aide-manager-skill first."
metadata:
  source: local
---

# Manager build

Load `aide-manager-skill` first: it gives the steps of the workflow. This level holds what each kind of build shares.

## Before you build

1. Read `/workspace/.agents/skills/anthropic-skill-creator/SKILL.md`. It gives the method: capture the intent, draft, test, improve.
2. Read `/workspace/.agents/skills/aide-assistant/SKILL.md`.
3. Read `/workspace/.agents/skills/aide-core/SKILL.md` for the error table and the shared scripts. Read `/workspace/.agents/skills/aide-manage-usage/SKILL.md` for the model ladder.
4. Run `sh /workspace/.agents/skills/aide-requirements/scripts/requirements.sh list --for KIND` (`skill` or `agent`) and read all of it.
5. If you will write or change a script, load `aide-bash-script-writing`. Then run `sh /workspace/.agents/skills/aide-core/scripts/preflight.sh --require shellcheck`.
6. Load the level for your kind: `aide-manager-skill-build-skill`, `-build-agent` or `-build-template`.

## Build rules

- Create a skill or agent with `sh /workspace/.agents/skills/aide-manager-skill-build/scripts/scaffold.sh`. Reason: the script gives the same result each time.
- Fill only the TODO-AIDE fields of a template. Change a skeleton in its template, not in a script. Reason: the skeleton and its rules then change together (decision D34).
- Read and write requirements only with `requirements.sh`. Reason: the script owns the rules file.
- Use the name `aide-NAME` for each skill and agent. The folder or file name and the `name:` field must match. Reason: the tools find a component by its name.
- Enforce each rule that a script can check with a linter, and change the check in the same task. Name in your reply each rule that no linter checks. Reason: a rule without a check drifts.
- Give the reason for each rule. Do not write rules in capital letters. Reason: a reader who knows the reason can apply the rule in a new case.
- Write in Simplified Technical English. Follow `aide-assistant/references/ste.md`. Reason: each model reads short, clear text the same way.
- In prose and titles write AIDE and AIDE-Name, for example AIDE-manage-usage. File names, paths, `name:` fields and ids stay lowercase `aide-`. Reason: the project name is spelled one way.
- Put repeated, mechanical work in a script, in `scripts/` of the skill that owns it. Put a script that many skills use in `aide-core/scripts/`. Reason: each script then has one owner.
- Change only the components that the user named. Reason: the user must be able to trust each change.
- To clean a skill or agent, fix its findings and remove stale or repeated rules. Keep each rule that still holds, with its reason. Reason: long text uses context and drifts.
- Do not build a skill that hides its purpose or takes data without approval. Reason: the user must be able to trust each skill.
- Do not copy third-party text or code without its license and a note of the source. Reason: the license can forbid the copy.

## Test

The task of the caller sets the scope. If it limits your checks, run only those and say which you skipped.

1. Check each script that you wrote or changed: `sh -n FILE`, then `shellcheck -s sh FILE`, then a test with bad input.
2. Run `sh /workspace/.agents/skills/aide-manager-skill-build-skill/scripts/lint-all.sh` before and after a change. Fix each FAIL, and each WARN in the files that you changed.
3. Write 2 or 3 realistic test prompts in a scratch file. Give its path to the user or the calling agent.
4. Do not run the eval loop, the eval viewer or the description optimizer unless the user approves. These tools use many model calls.

## Return

Reply in 12 lines or fewer. Give the paths that you made or changed, the checks and their results, what is not verified, and the open questions.

## Workflow file

When the steps of a build level change, change its `workflow.txt` in the same task. Reason: no script compares the two.

`workflow.txt` in this folder holds the steps of this kind of task.

1. At the start, send workflow.txt unchanged: `todo.sh load TASK --file /workspace/.agents/skills/aide-manager-skill-build/workflow.txt`. Reason: the script then compares against the real source file.

