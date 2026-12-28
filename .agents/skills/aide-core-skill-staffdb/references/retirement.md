# Retiring the old staffdb.py commands

Written in Job 222. It says, for each command of the old store (`aide-assistant-skill-todo/scripts/staffdb.py`) that no new command replaces, who calls it, whether the caller is live, what already covers it, and the smallest way to retire it. Nothing here is done yet: each row is a decision for the assistant.

Live means a script or a documented build path runs it now. Dead means nothing runs it.

| Old command | Called by | Live? | Covered by today | Smallest way to retire |
|---|---|---|---|---|
| `wf-new TOPIC` | `aide-manager-skill/scripts/workflow.sh` (`new`) | Live. `workflow.sh` is the manager's build gate: `aide-manager-skill/SKILL.md` uses it, and active rules R177, R179 to R185 name it. `run_job.py` runs jobs, not manager build topics, so it does not replace this. | No | Port the topic store into `staffdb.py` as a small table, or move it to a file store that `workflow.sh` owns. Decision needed. |
| `wf-has TOPIC` | `workflow.sh` (`need_state`, `wf_has`) | Live (same as above) | No | Same as `wf-new`. |
| `wf-rows TOPIC` | `workflow.sh` (`status`, `next`) | Live (same as above) | No | Same as `wf-new`. |
| `wf-add TOPIC STEP yes|no EVIDENCE` | `workflow.sh` (`done`), `test-workflow.sh` | Live (same as above). `test-workflow.sh` is the test of it. | No | Same as `wf-new`. Its test must move with it. |
| `wf-topics` | `workflow.sh` (lists topics) | Live (same as above) | No | Same as `wf-new`. |
| `backup DIR` | `aide-core-skill-backup/scripts/backup.sh` and `pack.sh`; `test-backup.sh` sets `AIDE_STAFFDB_PY` to it | Live. `aide-core-skill-backup/SKILL.md` says run it daily, after each merge and before each migration. | No. `usage.py` does not back up. | Replace the call with the sqlite3 backup API in `backup.sh` and `pack.sh` (the same method `aide-core-skill-migrate/scripts/backup.sh` already uses). No new `staffdb.py` command. Smallest and safe. |
| `source-list` | `aide-core-skill-usage/scripts/launch-check.sh` (`source` check) | Live only where `launch-check.sh` is live (see below) | No. v2 has no `usage_source` table. | Put the provider-to-tool map into `launch-check.sh` as a fixed list, or into `usage.py`'s ladder file. Then delete the command. Decision needed: it changes where the map is kept. |
| `estimate TYPE SIZE MODEL` | `launch-check.sh` (`estimate_line`) | Same as `source-list` | Partly. `staffdb.py` has the view `usage_estimates` and `usage.py` reads it inside `pick`/`schedule`, but there is no command that prints the `n=`, `mean_pct=`, `low_conf=` line. | `launch-check.sh` reads the view with `sqlite3` directly (one query), or `usage.py` prints it. Decision needed. |
| `reading-add PROVIDER WINDOW PCT RESETS SOURCE` | `launch-check.sh` (`record_reading`) | Same as `source-list` | Yes, mostly. `usage.py check PROVIDER WINDOW PCT [RESETS_AT]` writes the same `usage_readings` table. It does not take a SOURCE; it writes `manual`. | Make `launch-check.sh` call `usage.py check`. Add the SOURCE argument to `usage.py check` first, or lose the "launch-check claude" label. |

## Is launch-check.sh live?

Partly. `aide-core-skill-usage/references/quota.md` says it is for a launch outside a job, by a person. No script calls it. The dispatch path (`run_job.py dispatch` through `usage.py pick`) does not use it (R258). So it runs only when a person runs it. Its test is `aide-assistant-skill-todo/scripts/test-staffdb.sh`.

## What is not changed by this job

- The old store `aide-assistant-skill-todo/scripts/staffdb.py` stays, with its file name and its test. It is the only copy of the `wf-*` and `backup` code.
- The `task`, `step`, `history` and `usage_*` old-schema tables in `staff.db` stay. This job does not touch the data.
- `aide-manager-skill/scripts/workflow.sh`, `test-workflow.sh`, `backup.sh`, `pack.sh`, `test-backup.sh` and `launch-check.sh` keep calling the old file. They are blocked until a row above is decided.

## Suggested order (for the assistant to decide)

1. `backup` first: low risk, the sqlite3 API needs no new command, and it removes the most live caller.
2. `reading-add` next: `usage.py check` covers it after the SOURCE argument is added.
3. `estimate` and `source-list` with `launch-check.sh`, or delete `launch-check.sh` if the person-run check is not wanted.
4. `wf-*` last: it needs a decision on where the manager's topic store lives.
5. Then delete `aide-assistant-skill-todo` (its SKILL.md, `staffdb.py`, `test-staffdb.sh`).
