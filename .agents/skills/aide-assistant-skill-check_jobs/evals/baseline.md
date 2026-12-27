# Baseline without the skill (R185)

Method: read-only run of `run_job.py list`, the only tool the assistant has without this skill, and reasoning from its output. No fresh session was started. Run on the live data of 2026-12-27.

| Prompt | What `run_job.py list` gives | Result |
|---|---|---|
| 1 Running too long or idle workers | Lists jobs with a status and a STALLED? hint for some running jobs. No run time per job, no worker busy or idle. | Partly failed: idle workers cannot be seen |
| 2 What runs and what it waits for | Job number, status, model, title. No run time, no gate or step it waits at, no worker state. | Failed: "waits for" is missing |
| 3 Judging with no judge, approval gate | Shows judging jobs, but not whether a verdict exists, and no approval gate. | Failed: neither can be seen |

Conclusion: prompts 2 and 3 failed and prompt 1 failed in part, so the skill is needed. The skill's script gives run time, worker state, the step each job waits at and the flags.
