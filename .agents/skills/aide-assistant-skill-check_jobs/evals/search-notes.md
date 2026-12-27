# Search notes (R181, R182)

## Inward search (R181)

Run: `sh .agents/skills/aide-core-skill-localsearch/scripts/inward.sh --max 8 timer job check` on 2026-12-27. Result:

- Job 32, `aide-assistant-skill-handoff-timer` (closed): the handoff timer. This skill extends it and reuses its `automation.create` procedure and its interval; it builds no second system.
- Job 214 (this job), and its commits 345aad4, e9ec1d1, f902dc5, 208d1ec, 21eab9a on branch task/check-jobs, unmerged.
- Filed deliverables from older jobs (staff db, status, server facts): no earlier job-check script.
- No decision and no earlier script that lists open jobs with run time and worker state. `run_job.py list` and `audit` exist and cover stalled runs only (see baseline.md).
- A timer named 'aide-assistant: check on jobs' already runs in the harness. SKILL.md uses that name.

## Outward search (R182)

No web search was made. Reason: the skill is a read-only listing script over two local SQLite files, and the timer uses the automation tools that `aide-assistant-skill-handoff-timer` already documents. Nothing outside the office decides how it works.

Automation tools: `automation.list` and `automation.create` (Code Mode), read from `aide-assistant-skill-handoff-timer/SKILL.md`. I did not call them in this job, so the timer itself was not created by this job.
