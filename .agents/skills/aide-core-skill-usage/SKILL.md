---
name: aide-core-skill-usage
description: "Use before you dispatch a task or pick a model, to record what each provider has left, and to score the quality of a finished task. Runs scripts/usage.py."
metadata:
  source: local
---

# Usage

The tool is `scripts/usage.py`; start it with `python3 -I` and a command from the table.

| Command | What it does |
|---|---|
| `check` | Shows the last reading per provider and window. |
| `check PROVIDER WINDOW PCT_LEFT [RESETS_AT]` | Records a reading. |
| `pick TYPE DIFFICULTY` | Best scored quality, then the cheaper model; else the order in `scripts/models.tsv`. |
| `record TASK 1-5` | Scores a task after its last subtask. |

- Gemini calls are counted by itself, per Pacific day, from OpenCode's database. A model stops at 80% of its limit. Reason: calls per day are limited.
- Sandbox calls are counted after `sandbox.sh result`, if the image's runner reports them.
- Calls from other apps are not counted.
- Score with `references/rubric.md`.
- A script cannot read the Claude quota. Read `quota_status` inside `execute`, then pass the numbers to `check`. Without that tool, skip this.
- A provider with less than 15% left in a window that has not reset is not picked.
- Cost per subtask is the session's token count, read from OpenCode's database. It needs no action.
- In other tools no token count exists; `--quota` can record a percent instead.
- The older skill aide-manage-usage still holds the error table and the model notes.
