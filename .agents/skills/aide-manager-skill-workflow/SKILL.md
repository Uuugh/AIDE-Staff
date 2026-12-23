---
name: aide-manager-skill-workflow
description: "Use always when you write, change or check the workflow.txt of any AIDE skill or agent, when a skill needs a workflow, and when a correction of how we build things must become part of the manager standard (D113). Holds the workflow.txt format, the gate rules, the dispatch rule (D112), the template and workflow-lint.sh."
metadata:
  source: local
---

# Manager skill workflow

The manager is the AIDE standard (D113). A workflow.txt holds the numbered steps of a skill or agent, and a script hands them out in order. This skill holds how to write, change and check that file, and how a correction becomes a standard. A step list that only lives in a model's memory gets skipped.

## Steps

1. Run `sh .agents/skills/aide-manager-skill-workflow/scripts/workflow-lint.sh NAME` and note each finding.
2. Write or change `.agents/skills/NAME/workflow.txt` from `templates/workflow.txt` by the Format and Gate rules.
3. For a step that needs another skill, dispatch a job (Dispatch rule). Do not load that skill in the step.
4. For a correction, follow Correction becomes standard.
5. Run `workflow-lint.sh NAME` again. Fix each FAIL that you caused.
6. Run `sh .agents/skills/aide-manager-skill-workflow/scripts/test-workflow-lint.sh` when you changed the linter.

`workflow-lint.sh --all` lists each skill that has no workflow.txt. It reports only. It creates no file.

## Format

The format comes from the existing files, not from a plan. Seven of the eight files on main follow it. `aide-assistant/workflow.txt` has no title line; the linter flags it.

- Line 1 is a title: `Workflow of NAME. Source: its SKILL.md.` Reason: the older todo.sh needs a title line, and job.py skips non-step lines.
- Each other line is one step: `N. text`, numbered from 1 with no gap. Reason: the script hands out steps by their order.
- One instruction per step, in plain words. Reason: a step that holds two actions hides one of them.
- A blank line or a line that starts with `#` is a comment. job.py ignores it. Reason: the file is read by job.py as a list of steps.
- Every skill and agent has a workflow.txt (R202). Reason: a workflow that exists only in prose is not followed in order.

## Gate rules

- End a step with ` [gate]` only when it needs the assistant's ok (R223). Reason: each gate stops the worker.
- Gate the approval of the requirements, the start of the build and the return before the commit. Reason: these are the points where the user's trust is at stake.
- Put `[gate]` last on the line, after the text. A step that holds only `[gate]` has no text and fails. Reason: job.py strips a trailing `[gate]` and nothing else.

## Dispatch rule (D112)

A step that calls another skill is a `job.py dispatch` step. It becomes a job with its own steps and requirements. It is never an inline `Load skill X` or `Read skill X` step. Reason: the user decided that calling a sub skill uses dispatch (D112), so the called work gets its own steps, gates and evidence.

`workflow-lint.sh` reports a step that starts with Load or Read and names an existing skill, as `D112`.

R197 says to load the parent skill of a manager level first. That conflicts with D112. The linter reports each step as a `D112` FAIL and adds a separate `R197` line where R197 asks for the load. This skill does not settle the conflict. The user decides, and the decision goes in as a correction.

## Correction becomes standard

When the user corrects how we make things (D113), the correction goes into the manager skill that owns the work:

1. Record the correction in the decision log. Take its id.
2. Pick the manager skill that owns that kind of work: `aide-manager-skill-build-skill`, `-build-agent`, `-build-template` or this skill.
3. Add a step to its workflow.txt, or a requirement with `requirements.sh`. Put the decision id in the reason. Use no second copy of an existing rule (R63).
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
- Give a subagent job no branch of its own; a task is what the user asks for and its jobs share the task branch. Reason: one branch per job made 49 task/ branches in one evening (D105, D117).

No linter checks these eight rules. They are judged at review.

## Files

- `templates/workflow.txt`: the skeleton. Replace each TODO-AIDE marker.
- `scripts/workflow-lint.sh`: the check. `--help` lists its findings and exit codes.
- `scripts/test-workflow-lint.sh`: the test with bad input.
