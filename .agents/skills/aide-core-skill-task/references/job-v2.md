# job.py (v2): jobs, job_steps, job_validations

Built 2026-12-22 alongside the old `task.py`. Not yet the default: `task.py` is still what
`SKILL.md` documents and what the manager's `workflow.sh` calls. This is where the new tool
lives until the cutover is approved. Read `aide-core-skill-staffdb/references/schema-v2.sql`
for the full table shapes, or `aide-core-skill-staffdb/references/rosetta.md` for a one-page
index of every table, column and command (this doc included).

Call `job.py` the same way `task.py` is called: `python3 -I .agents/skills/aide-core-skill-task/scripts/job.py COMMAND`, `--help` prints the forms.

## Assistant

1. Write the steps, one per line, `[gate]` on each that needs your check. Write the
   requirements in a second file, one per line, `[mechanical]` or `[observable]` where a
   script can check it; anything else is `[judged]` by default.
2. Rate the difficulty 0-5 (same rubric as the old tool).
3. Decide if the job holds personal data, secrets or private code; if so `--private yes`.
4. Dispatch it: `dispatch --agent A --skill S --type T --difficulty N --title TEXT --steps FILE --requirements FILE --model M`.
5. Omit `--steps` and add `--status backlog` to park an assignment with no workflow yet.
6. On `wait`, check the evidence: `step_gate JOB_ID pass` or
   `step_gate JOB_ID fail --reason TEXT [--amend TEXT]`.
7. When every step is done, the job is `judging`. For each requirement, judge it:
   `judge JOB_ID VALIDATION_ID pass|fail --judge NAME [--reason TEXT]`.
8. `--judge human` is always final: it overrides any model verdict already given.
9. When the job is `done`: `usage_v2.py record JOB_ID 1-5`, then `close JOB_ID`.
10. If a requirement fails, the job is `failed`, not `done`; it never reaches `close`.

## Subagent

1. `step_begin JOB_ID`. Do only the step it prints.
2. `step_complete JOB_ID --note TEXT --evidence PATH`.
3. Repeat on `continue`. On `wait` or `done`, return what it printed and stop there.

## What changed from task.py

| Old | New | Why |
|---|---|---|
| String task id (`t1`), `.validate` child task | Integer `job_id`, requirements on the same job | Validation judges requirements, it isn't a separate workflow |
| `subtask_gate fail` rewrites the same row | `step_gate fail` creates a new `job_steps` row (`redo_of_step_id`) | The old attempt's evidence is never overwritten |
| One quality score per task (`score` table) | A `usage_runs` row with `job_id` set, `step_id` NULL, `quality` set | Reuses one table instead of a second one |
| No backlog | `jobs.status = 'backlog'`, no steps until picked up | An assignment can be parked before it's scheduled |
| No prediction | `usage_v2.py schedule` packs backlog jobs onto models that still have room (see `aide-core-skill-usage/references/scheduler.md`) | Reactive-only usage was a named hazard |

## The instantiated workflow is fixed (user decision, 2026-12-22)

Once a job's `job_steps` are written (at dispatch or at `--job` activation), no new
`step_seq` is ever added. `step_gate fail` and `step_reset` only ever redo an existing step.
Neither ever adds one. Real new work found mid-job becomes a new job, a sub-job via
`parent_job_id` if it belongs to this one. There is deliberately no "insert a step into a
running job" command. `current_step()`/`running_step()` are hardened against it anyway. A
`done` step_seq is permanent, and the running step is found by its own status flag, not
recomputed. Direct database edits happen in practice even without an API for it.

## Known gaps, not yet built

- No cutover of `workflow.sh` / `todo.sh` / `backup.sh` (they use a separate, older
  `staffdb.py` fork in `aide-assistant-skill-todo`). The old and new systems share one
  physical `staff.db` file but write to different tables; nothing has collided since the
  2026-12-22 fix (see commit `119d5cc`).
- The old `task` rows (14) are not imported.
- The 942-row to-do list is only partly imported. 31 jobs are imported: the 5 core agents,
  their skills, and the standalone core/coder skills. See the script in `one-time-imports/`
  (already run; do not run it again, it would duplicate the jobs). The rest of the 942 rows,
  general ops and infra items, are deliberately left out. Mapping a flat checklist onto
  `jobs`/`job_steps` is a design question, not a mechanical port.
- `MIN_SAMPLE`/`MARGIN_PCT` in `usage_v2.schedule()` (3 runs, 2%) are a starting guess, not
  tuned against real data. Groq's two models are assumed NOT pooled (each 100 RPD on its
  own); unlike OpenRouter's stated pool, this is unverified.
- `pick()` (single-job, reactive) and `schedule()` (backlog-wide, predictive) don't share
  logic and can disagree; `dispatch --job` always uses `pick()`, never `schedule()`'s plan.
- Worker identity is only as strong as `OPENCODE_SESSION_ID`. Claude Code, Codex and
  Copilot set none, so `not_the_worker()` does nothing there. Nothing stops any caller from
  passing `--judge human` and having it treated as final. This is inherited from the old
  system's identical design, not introduced here. `step_reset`'s own narrower fix, below,
  does not solve it. Treat `--judge human` as trusted only when you control every caller.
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
- A `done`/`failed` job had no path for a human to revise a verdict.
- `schema-v2.sql` and `migrate_v2.py` had already drifted from the live code.

See commits `74aa3d6`, `2f13bd7`, `cd7e829` and `test_schema_sync.py` (guards against the doc
drifting again). Lesson taken: hand-seeded test fixtures hid real bugs. They only showed up
against the real `begin()`→`complete()` code path, or a copy of the live database.
