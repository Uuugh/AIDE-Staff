---
name: aide-core-skill-usage
description: "Use when you mark the ladder after a quota or model error, when you score a finished job, and when you plan the backlog. Holds usage.py, which run_job.py dispatch calls to pick the model: the assistant never reads usage or picks a model before a dispatch (D151). Runs scripts/usage.py."
metadata:
  source: local
---

# Usage

This skill is a suite of tools that track the usage of the different providers and estimate how much usage remains.

The tool is `scripts/usage.py`; start it with `python3 -I` and a command from the table.

| Command | What it does |
|---|---|
| `check` | Shows the last reading per provider and window. |
| `check PROVIDER WINDOW PCT_LEFT [RESETS_AT]` | Records a reading. |
| `pick TYPE DIFFICULTY [--private] [--sandbox]` | Best scored quality, then the cheaper model; else the order in `usage-ladder.md`. `--sandbox` allows rows marked sandbox. |
| `cooldown MODEL [UNTIL] REASON` | Skips MODEL until UNTIL (like 2026-12-28T00:00:00Z; default the end of the UTC day). `check` lists the active ones. |
| `record JOB_ID 1-5` | Scores a job after its last step. |

Layers (D155). Each layer reads only the one below it:

1. Start and stop events: a subagent runs `step_begin` and `step_complete`. It passes no quota numbers.
2. Dispatch (`run_job.py`) records the events in `usage_runs`, and writes cooldowns when a model fails (`run_job.py failover`, which calls `cooldown`).
3. Tables in staff.db hold the dated facts: `usage_readings`, `model_cooldowns`, `usage_runs`. Call counts come from OpenCode's database.
4. Estimates are views over those tables (`usage_estimates`).

Only `cooldown` writes `model_cooldowns` (D152). Reason: one writer keeps the dates in one place. To move a failed job to the next model use `run_job.py failover` (skill `aide-core-skill-run-job`), not `cooldown` by hand.
| `schedule` | Plans the backlog: each job gets the cheapest model that still fits. Writes nothing. See `references/scheduler.md`. |

`dispatch` calls `pick` itself. The assistant never runs `check` or `pick` before a dispatch and never passes `--model` (D151, R258). After a quota error, mark `usage-ladder.md` and `usage-errors.md`, then dispatch again.

- Gemini calls are counted by itself, per Pacific day, from OpenCode's database. A model stops at 95% of its limit, and for the rest of the day after a 429. Reason: calls per day are limited.
- Sandbox calls are counted after `sandbox.sh result`, if the image's runner reports them.
- Calls from other apps are not counted.
- `usage-ladder.md` is the one model list; the tool reads its table. Put the reset date in "Retry after".
- "Use for" names task types, `easy` or `any`; a row marked `sandbox` is picked only with `--sandbox`. Matching rows come first.
- Free models may train on what they receive. Pass `--private` to `pick`, or `--private yes` to `dispatch`, for any task with personal data, secrets, images or private code. Reason: a free provider can keep and reuse them.
- `opencode/big-pickle` is for the sandbox only. Reason: it is a free model that may train on its input, and the sandbox is where untrusted code runs with no secrets.
- Score with `references/rubric.md`.
- A script cannot read the Claude quota. Read `quota_status` inside `execute`, then pass the numbers to `check`. Without that tool, skip this.
- A provider with less than 15% left in a window that has not reset is not picked, and a model on cooldown is not picked.
- Cost per step is the session's token count, read from OpenCode's database. It needs no action.
- In other tools no token count exists; `--quota` can record a percent instead.
- The ladder is `usage-ladder.md`, errors are `usage-errors.md`, and the manual launch steps outside a job are `references/quota.md`, which also holds the readings log and estimate of `scripts/usage.sh` (Claude quota, cost per point, trend, projection).

`aide-core-skill-staffdb/references/rosetta.md` indexes every table and command of the staff system.
