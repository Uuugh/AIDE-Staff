---
name: aide-core-skill-run-job
description: "Use whenever a job is given to a subagent, a subagent works through a job, or someone passes or fails a gate, judges or closes a job. Runs scripts/run_job.py, which hands out one step at a time."
metadata:
  source: local
---

# Job

Run `python3 -I .agents/skills/aide-core-skill-run-job/scripts/run_job.py COMMAND`. `--help` prints the forms.

Words (R243, D117, R257):
- A task is what the user asks for. It owns one branch, `task/NAME`.
- A job is one worker assignment inside a task. One job makes one branch with several commits.
- Jobs of one task share its branch and run one at a time. A different ask gets its own task and branch.
- A step is one line of a job's workflow. A step is not a job.

## Assistant

1. Restate the request in one line.
2. Write the steps, one per line, `[gate]` on each that needs your check. There is no requirements file: the requirements are the ids of `requirements.tsv` for `--agent` and `--skill`. A requirement of this job goes into `requirements.tsv` first (R180).
3. Rate the difficulty from 0 to 5. Give one point for each yes:
   - Does it change more than three files?
   - Are design choices needed?
   - Is there no example to copy?
   - Can code checks not verify it?
   - Is the cause or the requirement unclear?
4. Decide if the job holds personal data, secrets, images or private code. If so, add `--private yes`.
   Then run `dispatch --agent A --type T --difficulty N --title TEXT --steps FILE [--skill S]`. It also makes the review step and picks the reviewer's model, another model than the worker's.
   Omit `--steps` and add `--status backlog` to park a job; later `dispatch --job JOB_ID --steps FILE` starts it.
   `dispatch` reads the usage and picks the model itself. Do not read the usage and do not pass `--model` (D151).
5. Check the printed prompt against the request. Start the subagent with the printed model and prompt.
6. On `wait`, check the evidence. To pass: `step_gate JOB_ID pass`. Then resume the subagent.
   To fail: `step_gate JOB_ID fail --reason TEXT [--amend TEXT]`. It makes a new step row and keeps the old one.
7. `list` shows each open job. A running step with no activity for 10 minutes shows `STALLED?` and its failover command.
   A rate limit, a provider error, a stream error or a stall means the model failed: run `failover JOB_ID --reason TEXT`. It works on a running or waiting job. It puts the model on cooldown, picks the next model for the job's type, difficulty and private flag, resets a running step, and prints the new model and the launch prompt. Start a new subagent with them.
   A model that failed in a job is never picked again for that job. A private job never gets a free model; a free model refuses a prompt with a secret. When no model is left it keeps the cooldown, changes nothing else and says so: ask the user.
   Failover prints the job's state so far (worktree, commits, uncommitted files, done steps with evidence, the step to continue with its reason). The new worker continues that step and does not redo a done one. A second failover is refused while the model it moved to has not started a run: launch the printed prompt on that model instead.
   Never write `model_cooldowns` or `jobs.model` by hand. Use `step_reset JOB_ID --reason TEXT` only when the model works and the worker is gone. The layers of usage are in `aide-core-skill-usage`.
   A running step whose worker's turn has ended (`idle` in OpenCode) is held by a dead session. `step_begin` and `step_complete` refuse it and name the command: `step_release JOB_ID --reason TEXT`. It puts the step back to waiting with the reason in the step row, and is not limited by the 3 tries. A busy or unknown holder is refused.
   `audit` checks the run records without writing. It prints one line per problem and exits 1 if there is one: `OPEN-RUN` (running step, open run, idle over the stall limit), `NO-BEGIN` (running job, no running step, next step waiting over the limit), `NO-RUN` (done or waiting_approval step with no run row), `ORPHAN-RUN` (open run whose step is not running). Reason: each subagent must start and stop through dispatch, so a missing or open run shows a worker that did not (D155, D156).
8. When the last work step is done the job is `judging` and the command prints the reviewer's model and prompt. Start a subagent with them. The reviewer runs `step_begin` (linter first) and `judge JOB_ID ID[,ID] pass|fail --reason EVIDENCE [--step N]`. A failed review redoes a step in the same job: resume the worker with `step_begin`.
   You judge only with `--approved`, after the user said yes, with the user's words in `--reason`. Nobody types a judge name. The roles and the rules are in `aide-core-skill-staffdb/SKILL.md`.
9. Score it with the rubric of aide-core-skill-usage: `usage.py record JOB_ID 1-5`. Then `close JOB_ID`.

## Subagent

1. `step_begin JOB_ID`. Do only the step it prints.
2. `step_complete JOB_ID --note TEXT --evidence PATH`.
3. On `continue`, go to step 1. On `wait` or `done`, return what it printed and stop.
The reviewer's steps are in the reviewer prompt that the last `step_complete` prints.

## Rules

- A worker never runs `step_gate`, `judge`, `close` or `usage.py record`; the reviewer runs only `step_begin` and `judge`. Reason: work checked by its author is not checked.
- The tool refuses these from a session that worked on the job. Reason: a worker must not approve itself.
- Token cost per step is recorded by itself. Nobody passes numbers. Reason: hand-passed numbers get forgotten.
- After 3 failed tries of one step, change it with `--amend` or ask the user. Reason: a retry loop wastes usage.
- A job never gains a step after dispatch; the review step is made at dispatch. A failed review redoes a step, it adds none. New work found mid-job is a new job. Reason: the plan the assistant approved stays the plan.

`references/job-v2.md` holds the design notes and known gaps.
`aide-core-skill-staffdb/references/rosetta.md` indexes every table and command.
The old `task.py` is gone; its tests are in `scripts/test-run-job.sh` (body: `test-run-job.py`).
