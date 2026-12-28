# run_job.py: jobs, job_steps, job_validations

Built 2026-12-22. It is the only tool: the old `task.py` was removed in Job 89. The manager's
`workflow.sh` still reads the older `staffdb.py` fork of `aide-assistant-skill-todo`. Read
`aide-core-skill-staffdb/references/schema.sql` for the full table shapes, or
`aide-core-skill-staffdb/references/rosetta.md` for a one-page index of every table, column and
command (this doc included).

The commands and the steps for the assistant and the subagent are in `SKILL.md`.

## What changed from the old task tool (removed in Job 89)

| Old | New | Why |
|---|---|---|
| String task id (`t1`), `.validate` child | Integer `job_id`, requirements on the same job | Validation judges requirements, it is not a separate workflow |
| `subtask_gate fail` rewrote the same row | `step_gate fail` creates a new `job_steps` row (`redo_of_step_id`) | The old attempt's evidence is never overwritten |
| `--cause` and `--pos` on a failed gate | Not needed: the gate acts on the one waiting step; `step_reset` stops a stalled step | One step waits at a time |
| One quality score per task (`score` table) | A `usage_runs` row with `job_id` set, `step_id` NULL, `quality` set | Reuses one table instead of a second one |
| No backlog | `jobs.status = 'backlog'`, no steps until picked up | A job can be parked before it is scheduled |
| No prediction | `usage.py schedule` packs backlog jobs onto models that still have room (see `aide-core-skill-usage/references/scheduler.md`) | Reactive-only usage was a named hazard |

## The instantiated workflow is fixed (user decision, 2026-12-22)

Once a job's `job_steps` are written (at dispatch or at `--job` activation), no new
`step_seq` is ever added. The review step is one of them: it is written with the others and starts
after the last work step (Job 157). A failed review redoes a step in the same job. `step_gate fail` and `step_reset` only ever redo an existing step.
Neither ever adds one. Real new work found mid-job becomes a new job, a sub-job via
`parent_job_id` if it belongs to this one. There is deliberately no "insert a step into a
running job" command. `current_step()`/`running_step()` are hardened against it anyway. A
`done` step_seq is permanent, and the running step is found by its own status flag, not
recomputed. Direct database edits happen in practice even without an API for it.

## Known gaps, not yet built

- `todo.sh` is retired (D165). No cutover of `workflow.sh` / `backup.sh` / `launch-check.sh` (they use a separate, older
  `staffdb.py` fork in `aide-assistant-skill-todo`). The old and new systems share one
  physical `staff.db` file but write to different tables; nothing has collided since the
  2026-12-22 fix (see commit `119d5cc`).
- The old `task` rows (14) are not imported. The old `task`, `subtask`, `run`, `score` tables stay in `staff.db` as they are (old schema).
- The 942-row to-do list is only partly imported. 31 jobs are imported: the 5 core agents,
  their skills, and the standalone core/coder skills. See the script in `one-time-imports/`
  (already run; do not run it again, it would duplicate the jobs). The rest of the 942 rows,
  general ops and infra items, are deliberately left out. Mapping a flat checklist onto
  `jobs`/`job_steps` is a design question, not a mechanical port.
- `MIN_SAMPLE`/`MARGIN_PCT` in `usage.schedule()` (3 runs, 2%) are a starting guess, not
  tuned against real data. Groq's two models are assumed NOT pooled (each 100 RPD on its
  own); unlike OpenRouter's stated pool, this is unverified.
- `pick()` (single-job, reactive) and `schedule()` (backlog-wide, predictive) don't share
  logic and can disagree; `dispatch --job` always uses `pick()`, never `schedule()`'s plan.
- Worker identity is only as strong as `OPENCODE_SESSION_ID`. Claude Code, Codex and
  Copilot set none, so `not_the_worker()` does nothing there. `--judge` is gone: the judge role is
  derived (see `aide-core-skill-staffdb/SKILL.md`), and only `--approved` lets the assistant judge
  or overrule. A caller can still pass `--approved` without the user's yes; the same gap as
  `commit.sh --approved`. Only a separate principal that owns staff.db closes it.
- `step_reset` cannot fully tell the assistant's own accidental claim apart from a worker
  resetting its own step. Both look identical: same session, status `running`, nothing
  completed yet. It is bounded, not prevented. The same session can self-reset a step only
  once, since the earlier rejected row blocks a second attempt from that session. Every
  reset, like every `step_gate fail`, spends from the same shared `MAX_TRIES` budget.

## 2026-12-22: independent review found real bugs, since fixed

An Opus review (a different model, reviewing process and product) found several real
defects, verified and fixed the same day.

- `cost_pct`'s sign was flipped.
- `step_begin` never wrote `type`/`difficulty`/`provider` to `usage_runs`, so
  `usage_estimates` could never fill from real work. All scheduler tests had hand-seeded
  that data directly, hiding the bug.
- The migration's `quota_groups` seed was missing provider prefixes, so it could never
  match a real job's model id.
- A job with zero requirements got stuck in `judging` forever.
- A bad `validation_id` crashed instead of refusing.
- A `done`/`failed` job had no path for a human to revise a verdict (now: the assistant with `--approved`).
- `schema.sql` and the retired migration script had already drifted from the live code.

See commits `74aa3d6`, `2f13bd7`, `cd7e829` and `test_schema_sync.py` (guards against the doc
drifting again). Lesson taken: hand-seeded test fixtures hid real bugs. They only showed up
against the real `begin()`→`complete()` code path, or a copy of the live database.
