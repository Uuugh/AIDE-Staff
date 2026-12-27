---
name: aide-assistant-skill-check_jobs
description: Use whenever checking running jobs in AIDE staff.db. Lists active, judging, or waiting jobs with durations, worker status, and flags.
---

# Skill: aide-assistant-skill-check_jobs

# Check Jobs

Use this skill whenever checking running jobs in AIDE `staff.db`. It ensures the assistant regularly reviews active work, duration, worker status, and flags stalled jobs.

## Overview

The `check_jobs.py` script queries `staff.db` (respecting `AIDE_STATE_DIR`) and OpenCode `opencode.db` (`session_v2` table) via read-only SQLite URIs (`mode=ro`). It matches worker sessions by title: the session title starts with `Job N` followed by a non-digit or the end (so `Job 21` never matches job 214). It lists open jobs with run times, worker busy/idle states, waiting details, and flags such as tasks running longer than the limit named in the script, idle workers with running jobs, judging tasks with no verdict, or approval gates.

## Instructions

1. Run the check script:
   `python3 -I scripts/check_jobs.py`
2. Review the output table of active jobs, durations, worker state, and flags.
3. Report the findings to the user in a clean table format.
4. Never modify, kill, or stop any job automatically through this check.

## The timer

Extends `aide-assistant-skill-handoff-timer`; do not build a second system. When you dispatch a job, call `automation.list` in Code Mode, and if no timer named `aide-assistant: check on jobs` exists, create one (use the interval that `aide-assistant-skill-handoff-timer` names, confirmed by the user):

```js
await tools.automation.create({
  name: "aide-assistant: check on jobs",
  trigger: { type: "every", every: "<the interval that aide-assistant-skill-handoff-timer names>" },
  action: { type: "prompt", prompt: "Run python3 -I .agents/skills/aide-assistant-skill-check_jobs/scripts/check_jobs.py and tell the user in one table: what runs, how long, what it waits for. Do not stop, kill or edit any job." }
});
```

Delete the timer when no open job remains.

## Baseline and searches

- `evals/baseline.md`: the three prompts run without the skill (filed by the librarian).
- `evals/search-notes.md`: the inward and outward search.
- `tests/record.md`: the tests and the requirements they cover.
