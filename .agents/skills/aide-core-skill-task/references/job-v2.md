# job.py (v2): jobs, job_steps, job_validations

Built 2026-12-22 alongside the old `task.py`. Not yet the default: `task.py` is still what
`SKILL.md` documents and what the manager's `workflow.sh` calls. This is where the new tool
lives until the cutover is approved. Read `aide-core-skill-staffdb/references/schema-v2.sql`
for the full table shapes.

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

## Known gaps, not yet built

- No cutover of `workflow.sh` / `todo.sh` / `backup.sh` (they use a separate, older
  `staffdb.py` fork in `aide-assistant-skill-todo`). The old and new systems share one
  physical `staff.db` file but write to different tables; nothing has collided since the
  2026-12-22 fix (see commit `119d5cc`).
- No import of the old `task`/`list_item` rows into `jobs`. The to-do list alone has 942
  rows in a dotted hierarchy, with mixed done and not-done status. Mapping that onto
  `jobs`/`backlog` is a design question: what counts as a job versus a sub-step?
  It is not a mechanical port, so it is left for a separate decision.
- `MIN_SAMPLE`/`MARGIN_PCT` in `usage_v2.schedule()` (3 runs, 2%) are a starting guess, not
  tuned against real data. Groq's two models are assumed NOT pooled (each 100 RPD on its
  own); unlike OpenRouter's stated pool, this is unverified.
