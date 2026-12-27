---
name: aide-manager-skill-workflow
description: "Use always when you write, change or check the workflow.txt of any AIDE skill or agent, when a skill needs a workflow, and when a correction of how we build things must become part of the manager standard (D113). Holds the workflow hierarchy (top file, one chain per skill name), the number format, the gate rules, the dispatch rule (D112), the template, and the scripts workflow-lint.sh and workflow-tree.sh that lint and renumber the chain."
metadata:
  source: local
---

# Manager skill workflow

The manager is the AIDE standard (D113). Workflows work like skills (D177): a basic workflow sits at the top, and each skill adds only the steps it needs. The manager builds and maintains them; a script follows the hierarchy so no one renumbers by hand. A step list that only lives in a model's memory gets skipped.

`TREE` is `sh .agents/skills/aide-manager-skill-workflow/scripts/workflow-tree.sh`. `LINT` is `sh .agents/skills/aide-manager-skill-workflow/scripts/workflow-lint.sh`.

## Steps

1. Run `LINT NAME` and `TREE show NAME`. Note each finding and the steps that already apply.
2. Write or change `.agents/skills/NAME/workflow.txt` from `templates/workflow.txt` by the Hierarchy, Format and Gate rules. Add a step, renumber or remove one only with `TREE`, as in Change the numbers.
3. For a step that needs another skill, dispatch a job (Dispatch rule). Do not load that skill in the step.
4. For a correction, follow Correction becomes standard.
5. Run `LINT NAME` again. Fix each FAIL that you caused.
6. Run `sh .agents/skills/aide-manager-skill-workflow/scripts/test-workflow-lint.sh` and `test-workflow-tree.sh` in the same folder when you changed a script.

`LINT --all` checks every skill that has a workflow.txt. It reports only. It creates no file.

## Hierarchy

- The top file `.agents/skills/workflow.txt` is the basic workflow: 1 Restate the request and name what you work on. 2 Do the work. 3 Check it against your checklist. 4 Return the result in 12 lines or fewer [gate]. Reason: every job then has the same four stages, and a skill adds only what is special.
- The hierarchy is the skill name. Drop the last `-word` until a skill folder exists: the parent of `aide-manager-skill-build-skill` is `aide-manager-skill-build`, then `aide-manager-skill`, then the top. The parent of a skill with no existing parent folder is the top, so `aide-researcher-skill` and `aide-core-skill-run-job` follow the top. `aide-assistant-skill-conversation` follows `aide-assistant`, because that folder exists. The lookup reads the real folders (`scripts/workflow-chain.sh`, the only place of the rule), so a rename of a skill needs no change.
- A skill with no workflow.txt adds nothing and follows its parents. It is no finding, and R261 does not ask for a file.
- Dispatch loads the files down the chain and orders the steps by number (Job 206). Do not write a merge rule or a flat copy of the chain.
- The file of a skill holds only the steps that it adds. No title, no comment, no blank line, no section marker. Reason: the number places each step, and any other line is a second place to keep true.

## Format

- One step per line: `NUM. text`. NUM is `N`, `N.M` or `N.M.K`, with no leading zero. Reason: the number is the place, and `2.1` follows step 2.
- A skill below the top numbers a step under the parent step it follows, as a child of the nearest parent that has a step there. If `aide-manager-skill-build` adds 2.1, a level that adds a step after it uses 2.1.1. Reason: a later step added to a parent then never pushes a child.
- Numbers compare part by part as numbers: 2 < 2.1 < 2.1.1 < 2.2 < 2.10 < 3. Inside a file they rise. A number is used once in a chain.
- One instruction per step, in plain words. Reason: a step that holds two actions hides one of them.
- A step names the work, not a skill to load. The chain does the load. Reason: R260 and D112 no longer conflict.
- An old flat file (a "Workflow of" title line, steps 1 to N) is reported as an info line and adds no steps to a chain until it is moved. Move one chain at a time, with the manager chain as the example. Do not edit a flat file in place.

## Change the numbers

Never renumber by hand. `TREE` follows the hierarchy and changes a file and every skill below it:

- `TREE show NAME` prints the steps of the chain in number order, each with its owner. `TREE chain NAME` lists the files.
- `TREE renumber NAME OLD NEW`: step `OLD` of the skill becomes `NEW`. Each `OLD.x` in its file and in every skill below it becomes `NEW.x`, and each "step OLD" in their text becomes "step NEW". An upper step 2 that becomes 3 needs no other edit.
- `TREE insert NAME NUM --text TEXT`: adds a step. The later steps of the same parent move up by one, each in the file that owns it.
- `TREE remove NAME NUM`: deletes a step and closes the gap. It lists each orphan (a child step in the skill or below) and each "step NUM" reference, changes nothing and exits 1 while any is left. Fix them, then run it again.
- Each command is a dry run and prints the diff. Add `--apply` after you read it. A refused change (NEW in use, another parent, a broken order) changes nothing.

## Gate rules

- End a step with ` [gate]` only when it needs the assistant's ok (R223). Reason: each gate stops the worker.
- Gate the approval of the requirements, the start of the build and the return before the commit. Reason: these are the points where the user's trust is at stake.
- Put `[gate]` last on the line, after the text. A step that holds only `[gate]` has no text and fails. Reason: run_job.py strips a trailing `[gate]` and nothing else.

## Dispatch rule (D112)

A step that calls another skill is a `run_job.py dispatch` step. It becomes a job with its own steps and requirements. It is never an inline `Load skill X` or `Read skill X` step. Reason: the user decided that calling a sub skill uses dispatch (D112), so the called work gets its own steps, gates and evidence.

`LINT` reports a step that starts with Load or Read and names an existing skill, as `D112`. A path such as `aide-core/SKILL.md` names a file to read, not a call, and is not reported. R260 is met by the chain: the parent levels apply without a load step (D177).

## Correction becomes standard

When the user corrects how we make things (D113), the correction goes into the manager skill that owns the work:

1. Record the correction in the decision log. Take its id.
2. Pick the manager skill that owns that kind of work: `aide-manager-skill-build-skill`, `-build-agent`, `-build-template` or this skill.
3. Add a step to its workflow.txt (with `TREE insert`), or a requirement with `requirements.sh`. Put the decision id in the reason. Use no second copy of an existing rule (R63).
4. Run `workflow-lint.sh NAME` for the changed skill.

Reason: a correction that only lives in the chat is made again.

## Recurring errors

Source: the assistant handoff, verified facts of 2026-12-22 and 2026-12-23. Each one is a rule for every build step.

- Run grep on SKILL.md before you cite a section name. Reason: a cited section that does not exist misleads the reader.
- Claim a bug or syntax error only with the real output of `bash -n` or `shellcheck`. Reason: a claim without output cannot be checked.
- Commit no scratch-notes file into a skill or agent folder. Reason: the folder is the deliverable.
- Point each evidence path to your own worktree, never to the read-only staff folder. Reason: the gate cannot read evidence that is outside the worktree.
- When you report no gaps, name what you checked. Reason: "none found" without a scope proves nothing.
- Give a job's step list a fix step wherever a check can find a gap. Reason: a gap with no step to fix it is left open.
- When a tool error says a path does not exist, look at the path and at /etc/aide/tools.md before you say the tool is missing. Reason: the error names the configured path, not whether the tool is installed (D115).

No linter checks these seven rules. They are judged at review.

## Files

- `templates/workflow.txt`: the skeleton. Replace each TODO-AIDE marker.
- `scripts/workflow-chain.sh`: the chain lookup that the two scripts share. Source it; do not run it.
- `scripts/workflow-lint.sh`: the check. `--help` lists its findings and exit codes.
- `scripts/workflow-tree.sh`: show, renumber, insert and remove. `--help` lists the commands.
- `scripts/test-workflow-lint.sh` and `scripts/test-workflow-tree.sh`: the tests with bad input.
