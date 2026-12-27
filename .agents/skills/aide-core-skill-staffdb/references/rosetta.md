# staff.db v2 Rosetta: structure to purpose

One reference for every table, column and command of the job system, as it stands
2026-12-22. Read `schema-v2.sql` for the exact SQL; this page is the plain-language index.

## Tables

### tasks — one row per task (a group of jobs)

| Column | Purpose |
|---|---|
| task_id | The task's own id, written "Task 12: Title" |
| title | Short name |
| branch | The git branch of the task, if any |
| status | open by default |
| created | When the task was made |

Name a job as: Task 12: Rename skills, Job 118: Plan the skill renames, Agent Researcher.

### jobs — one row per job

| Column | Purpose |
|---|---|
| job_id | The job's own id |
| parent_job_id | Set when this job is a sub-job or a retry of another job |
| title | Short name |
| skill_name | The skill this job is about, if any |
| git_commit_sha | The commit the job ran against, if relevant |
| type | Matched against the usage ladder's "Use for" column, to pick a model |
| difficulty | 0-5, used with type to pick a model and to size the job |
| agent | Who dispatched it |
| assignment | The requirements as given; the context sent to the worker |
| status | backlog, waiting, running, judging, waiting_approval, done, failed, closed |
| model | The model doing the work |
| time_start, time_finished | When work began and ended |
| updated | Last change, any kind |
| meta | JSON for anything that doesn't need its own column: `private`, `depends_on` |
| task_id | The task this job belongs to (tasks.task_id). Empty on older jobs. Not parent_job_id, which is for sub-jobs and retries |

### job_steps — the workflow, one row per attempt

| Column | Purpose |
|---|---|
| step_id | This row's own id |
| job_id | Which job |
| step_seq | Position in the workflow. Fixed once written: see job-v2.md |
| step | The step's text |
| gate | 1 if the assistant must approve it before the next step |
| status | waiting, running, waiting_approval, done, rejected |
| redo_of_step_id | Set on a redo: points at the rejected attempt |
| model, session_id | Who is doing this attempt |
| prompt | What was sent, so another model can take over |
| output, evidence, reason | What was done, proof of it, why it was rejected (if it was) |
| updated | Last activity; a script finds stalled work from this |
| meta | JSON for anything else |

### job_validations — the validation, one row per requirement

| Column | Purpose |
|---|---|
| validation_id | This row's own id |
| job_id | Which job |
| requirement | The requirement's text |
| kind | mechanical (a script checks it), observable (run it and check), judged (a model judges it) |
| status | open, passed, failed, dropped (never deleted) |
| evidence | What proves the verdict |
| updated, meta | As above |

### verdicts — every opinion on one validation

| Column | Purpose |
|---|---|
| verdict_id | This row's own id |
| validation_id | Which requirement |
| judge | A script name, a model id, or `human` |
| verdict | pass or fail |
| reason, at | Why, and when |

Rule: a `human` verdict is final. A later human verdict can still revise it.

### job_history — the append-only log

One row per event: `job_id`/`step_id`/`validation_id` (whichever applies), `ts`, `actor`,
`level` (debug/info/warning/error/critical), `event`, `text`.

### usage_runs — what one run cost and how it ended

| Column | Purpose |
|---|---|
| run_id | This row's own id |
| step_id, job_id | Which step and job (step_id is null for a usage.py record score row) |
| provider, model, type, difficulty | What ran, and its category (for usage_estimates) |
| started, ended | When |
| cost_pct | Quota spent: start minus end. Null if either reading is missing |
| tokens, tok_start, tok_end | Token counts |
| outcome | ok, rate_limit, overload, error, stalled |
| error, retry_after | Detail on a failure |
| quality | 1-5, set once per job by usage_v2.py record |
| session_id | Whose session ran it |

### usage_readings — what a provider says is left

`provider`, `window` (five_hour, week, day...), `pct_left`, `resets_at`, `at`, `source`.

### quota_groups — DATA: which models share one usage ceiling

`provider`, `model`, `group_name`, `unit` (requests or pct), `limit_per_window`, `window`.
A model can have more than one row (Claude: one for five_hour, one for week). The only
provider-specific thing in the whole scheduler; everything else is one shared function.

### model_cooldowns — skip this model until

`model`, `until`, `reason`. Set after a rate-limit or overload error.

### usage_promos — a window where usage counts at a different rate

`provider`, `starts`, `ends`, `factor` (0.5 = costs half as much), `note`. Keeps
`usage_estimates` honest during a promo like a holiday 2x.

### usage_estimates — VIEW: predicted cost, normalized for promos

`model`, `type`, `difficulty`, `n` (sample size), `mean_cost_pct`, `mean_quality`.

### job_dashboard — view only

`job_id`, `cleared`. Not a verdict of any kind.

### todo_item — the old to-do list

Read-only from run_job.py's point of view; `aide-assistant-skill-todo` owns it.

## Commands

### run_job.py (the assistant and subagents)

| Command | Who | Does |
|---|---|---|
| `dispatch --agent --type --difficulty --title --steps [--requirements] [--model] [--private yes] [--status backlog]` | assistant | New job. `--status backlog`: park it with no steps yet |
| `dispatch --job ID --steps FILE [--requirements FILE] [--model]` | assistant | Turn a backlog job into a working one. Refuses if `meta.depends_on` names an unmet job |
| `step_begin JOB_ID [--quota PCT]` | subagent | Prints the next step |
| `step_complete JOB_ID --note TEXT [--evidence PATH] [--quota PCT]` | subagent | Finishes the current step |
| `step_gate JOB_ID pass` | assistant | Approves a gated step |
| `step_gate JOB_ID fail --reason TEXT [--amend TEXT]` | assistant | Rejects it; makes a redo row |
| `step_reset JOB_ID --reason TEXT` | assistant | Un-stucks a running, not-yet-gated step whose worker is gone |
| `judge JOB_ID VALIDATION_ID pass|fail --judge NAME [--reason TEXT]` | either | Records a verdict on one requirement |
| `close JOB_ID` | assistant | Seals a done, scored job |

### usage_v2.py (the assistant)

| Command | Does |
|---|---|
| `check [PROVIDER WINDOW PCT [RESETS_AT]]` | Records a quota reading, or shows all |
| `pick TYPE DIFFICULTY [--private]` | One job's model, by past quality then ladder order |
| `record JOB_ID QUALITY` | Scores a done job 1-5 |
| `schedule` | The whole backlog, packed onto models that still have room |

### staffdb_v2.py (either)

`read [JOB_ID]`, `edit JOB_ID title|type|difficulty VALUE`, `clear`/`unclear JOB_ID`
(dashboard view only).

### migrate_v2.py

Already run once against the live `staff.db` (2026-12-22): creates the tables additively,
seeds `quota_groups` from the ladder. Safe to run again (adds nothing new). Never touches
the old `task`/`subtask`/`run`/`score`/`history`/`dashboard`/`list_item` tables.
