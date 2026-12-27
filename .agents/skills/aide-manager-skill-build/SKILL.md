---
name: aide-manager-skill-build
description: "Use always at the build step of an AIDE skill, agent or template, before the level for that kind. Holds the shared start steps, build rules, tests, return format and scaffold.sh. Load aide-manager-skill first."
metadata:
  source: local
---

# Manager build

Load `aide-manager-skill` first: it gives the steps of the workflow. This level holds what each kind of build shares.

## Before you build

1. Read `.agents/skills/anthropic-skill-creator/SKILL.md`. It gives the method: capture the intent, draft, test, improve.
2. Read `.agents/skills/aide-assistant/SKILL.md`.
3. Read `.agents/skills/aide-core/SKILL.md` for the error table and the shared scripts. Read `.agents/skills/aide-core-skill-usage/references/quota.md` for the model ladder.
4. Run `sh .agents/skills/aide-requirements/scripts/requirements.sh list --for KIND` (`skill` or `agent`) and read all of it.
5. If you will write or change a script, load the coder skill for its language: `aide-coder-skill-bash` for shell, `aide-coder-skill-python` for Python. Then run `sh .agents/skills/aide-core/scripts/preflight.sh --require shellcheck` for shell, or `--require python3` for Python.
6. Load the level for your kind: `aide-manager-skill-build-skill`, `-build-agent` or `-build-template`.

## Build rules

- Create a skill or agent with `sh .agents/skills/aide-manager-skill-build/scripts/scaffold.sh`. Reason: the script gives the same result each time.
- Fill only the TODO-AIDE fields of a template. Change a skeleton in its template, not in a script. Reason: the skeleton and its rules then change together (decision D34).
- Read and write requirements only with `requirements.sh`. Reason: the script owns the rules file.
- Use the name `aide-NAME` for each skill and agent. The folder or file name and the `name:` field must match. Reason: the tools find a component by its name.
- Enforce each rule that a script can check with a linter, and change the check in the same task. Name in your reply each rule that no linter checks. Reason: a rule without a check drifts.
- Give the reason for each rule. Do not write rules in capital letters. Reason: a reader who knows the reason can apply the rule in a new case.
- Write in Simplified Technical English. Reason: each model reads short, clear text the same way.
- In prose and titles write AIDE and AIDE-Name, for example AIDE-manage-usage. File names, paths, `name:` fields and ids stay lowercase `aide-`. Reason: the project name is spelled one way.
- Put repeated, mechanical work in a script, in `scripts/` of the skill that owns it. Put a script that many skills use in `aide-core/scripts/`. Reason: each script then has one owner.
- Change only the components that the user named. Reason: the user must be able to trust each change.
- To clean a skill or agent, fix its findings and remove stale or repeated rules. Keep each rule that still holds, with its reason. Reason: long text uses context and drifts.
- Do not build a skill that hides its purpose or takes data without approval. Reason: the user must be able to trust each skill.
- Do not copy third-party text or code without its license and a note of the source. Reason: the license can forbid the copy.

## Test

The task of the caller sets the scope. If it limits your checks, run only those and say which you skipped.

1. Check each script that you wrote or changed: for shell, `sh -n FILE`, then `shellcheck -s sh FILE`; for Python, `python3 -I -m py_compile FILE`. Put its tests in a `test-NAME.sh` or `test-NAME.py` in the same `scripts/` folder, with bad input, and run it. Reason: a test file repeats the check after each change.
2. Run `sh .agents/skills/aide-manager-skill-build-skill/scripts/lint-all.sh` before and after a change. Fix each FAIL, and each WARN in the files that you changed.
3. Write 2 or 3 realistic test prompts in a scratch file. Give its path to the user or the calling agent.
4. Do not run the eval loop, the eval viewer or the description optimizer unless the user approves. These tools use many model calls.

## Return

Reply in 12 lines or fewer; `workflow.sh summary TOPIC` prints a start. Give the paths that you made or changed, the checks and their results, what is not verified, and the open questions.

## Workflow file

The workflows are a hierarchy (D177): the top `.agents/skills/workflow.txt`, then `aide-manager-skill`, this level, and the level for your kind each add the steps they own. The how is in `aide-manager-skill-workflow`; do not copy it here.

1. Dispatch loads the chain of your level and orders the steps by number (Job 206). Report each step with `run_job.py step_begin` and `step_complete`. Reason: the job then holds the real source files.
2. Mark only these steps as `[gate]`: the approval of the requirements, the start of the build and the return before the commit. Reason: each gate stops the builder, so a gate on every step makes the build slow.
3. When the steps of a level change, change its `workflow.txt` with `workflow-tree.sh` in the same task. Reason: the script shifts the steps and the references below it.
