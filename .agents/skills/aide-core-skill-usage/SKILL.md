---
name: aide-core-skill-usage
description: "Use before you dispatch a task, launch a subagent or pick a model, when checking quota or usage, after a quota or model error, and to score a finished task. Runs scripts/usage.py."
metadata:
  source: local
---

# Usage

The tool is `scripts/usage.py`; start it with `python3 -I` and a command from the table.

| Command | What it does |
|---|---|
| `check` | Shows the last reading per provider and window. |
| `check PROVIDER WINDOW PCT_LEFT [RESETS_AT]` | Records a reading. |
| `pick TYPE DIFFICULTY` | Best scored quality, then the cheaper model; else the order in `usage-ladder.md`. |
| `record TASK 1-5` | Scores a task after its last subtask. |

- Gemini calls are counted by itself, per Pacific day, from OpenCode's database. A model stops at 80% of its limit. Reason: calls per day are limited.
- Sandbox calls are counted after `sandbox.sh result`, if the image's runner reports them.
- Calls from other apps are not counted.
- `usage-ladder.md` is the one model list; the tool reads its table. Put the reset date in "Retry after".
- "Use for" names task types, `easy` or `any`. Matching rows come first.
- Free models may train on what they receive. Pass `--private` to `pick`, or `--private yes` to `dispatch`, for any task with personal data, secrets, images or private code. Reason: a free provider can keep and reuse them.
- Score with `references/rubric.md`.
- A script cannot read the Claude quota. Read `quota_status` inside `execute`, then pass the numbers to `check`. Without that tool, skip this.
- A provider with less than 15% left in a window that has not reset is not picked.
- Cost per subtask is the session's token count, read from OpenCode's database. It needs no action.
- In other tools no token count exists; `--quota` can record a percent instead.
- The ladder is `usage-ladder.md`, errors are `usage-errors.md`, and the older quota steps are `references/quota.md`.

A new tool (`usage_v2.py`, with `schedule`: a predictive packer for the whole backlog) is
being built alongside this one. It is not yet the default. See `references/scheduler.md` for
how it decides, and `aide-core-skill-staffdb/references/rosetta.md` for a full index of
every table and command across the new system.
