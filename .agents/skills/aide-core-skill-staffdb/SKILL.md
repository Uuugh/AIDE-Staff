---
name: aide-core-skill-staffdb
description: "Use whenever you read or edit a job in staff.db, or clear a job from the dashboard. Runs scripts/staffdb.py, which allows only valid changes."
metadata:
  source: local
---

# staff.db

Run `python3 -I .agents/skills/aide-core-skill-staffdb/scripts/staffdb.py COMMAND`.

| Command | What it does |
|---|---|
| `read [JOB_ID]` | Shows open jobs, or one job with its steps. |
| `edit JOB_ID title\|type\|difficulty VALUE` | Changes one field. |
| `clear JOB_ID`, `unclear JOB_ID` | Hides or shows the job on the dashboard. No job data changes. |

`dispatch` (skill aide-core-skill-run-job) writes new jobs. The old `task`, `subtask`, `run` and `score` tables are the old schema; they stay as they are.

## Rules

- Do not edit staff.db by hand or with SQL. Reason: the scripts keep the order, the gates and the history.

The agreed workflow and names are in `references/design.md`.

The schema jobs/job_steps/job_validations lives in `staffdb_v2.py`; the commands above are the
old-schema `staffdb.py`. See `references/rosetta.md` for a full index of
its tables and commands, `references/schema-v2.sql` for the exact SQL, and
`aide-core-skill-run-job/references/job-v2.md` for the cutover status.

## A job: workflow and validation (the one place that says how)

A job is a workflow plus a validation (design.md rows 5.1 to 5.4, D164). Tables: `jobs`, `job_steps`, `job_validations`, `verdicts`. Commands: `aide-core-skill-run-job`. Any other text points here.

| Part | What it is |
|---|---|
| Work steps | `job_steps` rows with `role = work`, written at dispatch from the lines of one `workflow.txt`. Dispatch takes the most specific one that exists; it replaces the more general ones and adds nothing to them. The order, most specific first: (1) the skill the job is about, `--skill`, when it is a skill (for `--agent aide-manager`, the build level of the subject instead: `aide-manager-skill-build-skill`, `-build-agent` or `-build-template`, as `--skill` is a skill, an agent file or a template); (2) the skill of `--agent`, which is the agent name plus `-skill`, or the agent name itself when that folder has no `workflow.txt` (aide-help and aide-assistant keep old skill names); (3) the common default, `WORKFLOW_DEFAULT` in `run_job.py`. When none exists, dispatch refuses and names each path it looked for. The title line (it starts with `Workflow of`) is skipped, every other line that is not blank or `#` is a step, and a trailing `[gate]` makes the step wait for the assistant. `--steps` is refused. Dispatch does not check the format of the file: `workflow-lint.sh` does. None is added later. |
| Review step | One more `job_steps` row, `role = review`, written at dispatch after the last work step. It starts only when the last work step is done, and the job is then `judging`. |
| Validation | `job_validations` rows, one per requirement id of `requirements.tsv`, with `requirement_id`. The ids come from `jobs.agent`, `jobs.skill_name` (the subject that `--skill` gave: a skill, an agent file or a template, which dispatch refuses when none exists) and the kind of the subject (`skill`, `agent` or `template`), so the kind-wide rules flow in, through one function: `staffdb_v2.requirement_rules`. Job 81 moves the source into staff.db and changes only that function. `kind` is `mechanical` when the id has a check, else `judged`. A line with an empty `requirement_id` is the catch-all: each step was done as asked. |
| Files of the review | When the review step starts, `review.sh` runs on the files the job's branch changed (`staffdb_v2.changed_files`, the working folder against `main`). Ids it reports and the job lacks are added; open ids it does not report are `dropped`. |
| Reviewer | `jobs.review_model`, picked by dispatch, never the worker's model. It is shown at dispatch. The reviewer prompt is printed when the last work step completes. |

Who writes which verdict (`verdicts.judge_role`):

| Role | Who | Rule |
|---|---|---|
| `script` | `run_job` itself, from `review.sh` | A `FAIL` or `PASS` line of the linter. The reviewer cannot overturn it (R207). |
| `reviewer` | The session that began the review step | Judges only the ids `review.sh` printed as `JUDGE`, and the catch-all, with evidence in `--reason` (R208). A session that worked a work step is refused. |
| `assistant` | The assistant, with `--approved` | The user said yes in chat. The assistant quotes the words in `--reason` (R158, D67). This is the only way to overrule a script, or to reopen a done or failed job. |
| `human` | nobody | Old rows only. 531 old verdicts all said `human`: those before Job 84 stay `human`, the 204 since then are marked `assistant`. Nothing writes `human` now. |

When every requirement has a verdict: all passed, the job is `done`. A fail redoes the last work step, or the step named by `judge ... fail --step N`, in the same job: that step's rows become `rejected`, a new `waiting` row and a new review step are written, and the job is `running` again. After 3 tries of one step the job is `failed`: ask the user. No new job is made.

No method tells the user from the assistant at the tool. The check is the session id (`not_the_worker`) plus the flag `--approved`; design.md "Not done or not enforced" says unsetting the session variable gets round it, and only a separate `aide-staff-db` principal would close it.

