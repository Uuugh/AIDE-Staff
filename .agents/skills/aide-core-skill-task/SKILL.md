---
name: aide-core-skill-task
description: "Use whenever a task is given to a subagent, a subagent works through a task, or someone passes or fails a gate, validates or closes a task. Runs scripts/task.py, which hands out one subtask at a time."
metadata:
  source: local
---

# Task

Run `python3 -I .agents/skills/aide-core-skill-task/scripts/task.py COMMAND`. `--help` prints the forms.
One task is one branch, `task/NAME`.

## Assistant

1. Restate the request in one line.
2. Write the subtasks, one per line, `[gate]` on each that needs your check. Put the checks in a second file.
3. Rate the difficulty from 0 to 5. Give one point for each yes:
   - Does it change more than three files?
   - Are design choices needed?
   - Is there no example to copy?
   - Can code checks not verify it?
   - Is the cause or the requirement unclear?
4. Decide if the task holds personal data, secrets, images or private code. If so, add `--private yes`.
   Then read the usage (`usage.py check`).
   Then run `dispatch TASK --agent A --type T --difficulty N --title TEXT --steps FILE --checks FILE`.
5. Check the printed prompt against the request. Start the subagent with the printed model and prompt.
6. On `wait`, check the evidence. To pass: `subtask_gate TASK pass`. Then resume the subagent.
   To fail: `subtask_gate TASK fail --cause work|subtask --reason TEXT [--amend TEXT]`.
7. A subagent with no activity for 10 minutes shows `STALLED?` in `staffdb.py read`.
   Stop it with `subtask_gate TASK fail --pos N --cause work --reason stalled`, then start a new subagent.
8. When the task is done, dispatch nothing new: start the reviewer on `TASK.validate` with the same commands.
9. A reviewer note starts with `PASS` or `FAIL`. A `FAIL` verdict cannot be passed. If validation fails: `subtask_gate TASK fail --pos N --cause work --reason TEXT`.
10. Score it with the rubric of aide-core-skill-usage: `usage.py record TASK 1-5`. Then `close TASK`.

## Subagent

1. `subtask_begin TASK`. Do only the subtask it prints.
2. `subtask_complete TASK --note TEXT --evidence PATH`.
3. On `continue`, go to step 1. On `wait` or `done`, return what it printed and stop.

## Rules

- A subagent never runs `subtask_gate`, `close` or `usage.py record`. Reason: work checked by its author is not checked.
- The tool refuses these from a session that worked on the task. Reason: a worker must not approve itself.
- Token cost per subtask is recorded by itself. Nobody passes numbers. Reason: hand-passed numbers get forgotten.
- After 3 failed tries of one subtask, change it with `--amend` or ask the user. Reason: a retry loop wastes usage.
- A failed subtask reopens it and every later one. Reason: later work was built on it.

A new tool (`job.py`, over jobs/job_steps/job_validations) is being built alongside this
one. It is not yet the default. See `references/job-v2.md` for its status and what changed,
and `aide-core-skill-staffdb/references/rosetta.md` for a full index of every table and
command across the new system.
