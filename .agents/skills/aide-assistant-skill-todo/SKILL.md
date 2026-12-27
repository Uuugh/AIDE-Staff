---
name: aide-assistant-skill-todo
description: "Use only to find the old gate store script staffdb.py, which workflow.sh, the backup scripts and launch-check.sh still call. Do not use it to gate, report or track a task: use aide-core-skill-run-job for that."
metadata:
  source: local
---

# Old gate store

`todo.sh` is retired (D165, Job 140). The to-do list is the jobs with status backlog, and workers report each step with `run_job.py step_begin` and `step_complete` (skill `aide-core-skill-run-job`).

This folder keeps only `scripts/staffdb.py`, the old-schema store, and `scripts/test-staffdb.sh`. Callers of `staffdb.py`: `aide-manager-skill/scripts/workflow.sh`, `aide-core-skill-backup/scripts/backup.sh` and `pack.sh`, `aide-core-skill-usage/scripts/launch-check.sh`. Another job retires them.

## Rules

- Do not edit staff.db by hand. Reason: the scripts own it, write each change in one transaction and keep the history.
- Run `sh .agents/skills/aide-assistant-skill-todo/scripts/test-staffdb.sh` after a change to `staffdb.py`. Reason: it uses a temporary state folder and never writes the real store.
