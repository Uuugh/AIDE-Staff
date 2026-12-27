# staff.db: agreed workflow, functions and names (user and assistant, 2026-12-21)

Old schema (2026-12-21). The `task`, `subtask`, `run` and `score` tables named here are kept as they are. New work uses jobs and steps, run by `aide-core-skill-run-job`.

| # | Job and steps | Who | Function |
|---|---|---|---|
| 1 | Restate the request | assistant | model |
| 2 | Dispatch | assistant | `dispatch` |
| 2.1 | Read job type, rate difficulty 0-5 | | `dispatch` |
| 2.2 | Check each provider's usage and reset | | `usage check` |
| 2.3 | Pick model: quality, then cost | | `usage pick` |
| 2.4 | Create job, steps, dashboard row | | `staffdb write` |
| 2.5 | Build the prompt | | `dispatch` |
| 2.6 | Return prompt, model, job id | | `dispatch` |
| 3 | Check prompt against intent, start subagent, send it | assistant | model |
| 4 | Execute | subagent | |
| 4.1 | Start step, start tracking | | `step_begin` |
| 4.2 | Complete it: continue or wait | | `step_complete` |
| 4.3 | If gated: pass, or fail with cause and adjustment | assistant | `step_gate` |
| 4.4 | Send next step; repeat 4.1-4.4 | staff.db | reply |
| 4.5 | After last: record cost | staff.db | `usage record` |
| 5 | Validate | reviewer | |
| 5.1 | Create validation of the job: the requirement ids of its agent and skill | staff.db | `dispatch` |
| 5.2 | `run_job` starts the review step after the last work step, prints the reviewer prompt; `review.sh` runs first, the reviewer judges the rest (D164, Job 157) | run_job | `step_begin`, `judge` |
| 5.3 | Record quality score | staff.db | `usage record` |
| 5.4 | Fail: a step is redone in the same job, no new job | run_job | `judge` |
| 6 | Close | assistant | |
| 6.1 | Close, clean scratch files, list paths | | `close` |
| 6.2 | Show result in one reply | | model |
| 6.3 | Commit; push after go-ahead [gate] | | `git` |
| 6.4 | Clear it from the dashboard | user | website |

The assistant saves context with `handoff.sh` after each of its steps.

## Names
| Name | Is |
|---|---|
| `staff.db` | the database (never call it "store") |
| `aide-staff-db` | the container meant to own it |
| `dashboard` | old-schema table (task_id, cleared), read by the website only |
| `aide-core-skill-staffdb` | read, edit, clear, unclear (dispatch writes) |
| `aide-core-skill-run-job` | dispatch, step_begin, step_complete, step_gate, close |
| `aide-core-skill-usage` | check, pick, record (replaces aide-manage-usage) |

Rules: one tool per skill with commands; add a command only when an existing one cannot do it.
Skill pattern aide-<agent|core>-skill[-<addon>[-<tool>]]. Difficulty (0-5, one point each): more than three
files; design choices needed; no example to copy; code checks cannot verify it; cause or requirements unclear.
Score: code checks pass or fail; quality 1-5 by a blind grader; rework from rejects for wrong work; cost.

## How the first build differs (2026-12-21)
- `staffdb.py` has read, edit, clear, unclear. It has no `write` command: dispatch writes.
- 4.5 cost is recorded by step_begin and step_complete (--quota), not by `usage record`.
- 6.1 close lists evidence paths; it deletes no files.
- 6.4 the website is not built; `staffdb.py clear` sets the flag.
- A validation note starts with `PASS` or `FAIL`; a `FAIL` verdict cannot be passed.

## Not done or not enforced (2026-12-21)
- Cost is automatic in OpenCode only (session tokens). Quota percent is still passed by hand.
- The tool refuses self-approval by session id. Unsetting the variable or editing staff.db still gets round it.
- aide-staff-db is not used. No dashboard website.
- Stall and stop: `staffdb.py read` flags 10 idle minutes; `step_reset` stops an running step.
- aide-manage-usage is now part of aide-core-skill-usage. workflow.sh still exists; todo.sh is retired (D165).
- Gate fail then resume is unit-tested, not tried with a live subagent. Trials used a free model only.

## After the hostile review and research (2026-12-21)
- Added: score only after validation; a worker cannot edit or hide its job; 3 tries then --amend; rubric.
- Added: Gemini calls per Pacific day, with sandbox calls (needs the image with the new aide-sandbox-run.sh).
- Open, shown by the review: unsetting or changing `OPENCODE_SESSION_ID` bypasses the self-approval check.
  Research: only a separate principal owning staff.db enforces it (aide-staff-db). Its caller identity is
  still self-reported while the assistant and workers share a container and user.
- Open choice for the user: should step_complete require evidence?
