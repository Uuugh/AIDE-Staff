---
name: aide-core-skill-staffdb
description: "Use whenever you read or edit a job in staff.db, or clear a job from the dashboard. Runs scripts/staffdb.py, which allows only valid changes."
metadata:
  source: local
---

# staff.db

Run `python3 -I .agents/skills/aide-core-skill-staffdb/scripts/staffdb.py COMMAND`.

| Command | What it does |
|---|---|
| `read [JOB_ID]` | Shows open jobs, or one job with its steps. |
| `edit JOB_ID title\|type\|difficulty VALUE` | Changes one field. |
| `clear JOB_ID`, `unclear JOB_ID` | Hides or shows the job on the dashboard. No job data changes. |

`dispatch` (skill aide-core-skill-run-job) writes new jobs. The old `task`, `subtask`, `run` and `score` tables are the old schema; they stay as they are.

## Rules

- Do not edit staff.db by hand or with SQL. Reason: the scripts keep the order, the gates and the history.

The agreed workflow and names are in `references/design.md`.

The schema jobs/job_steps/job_validations lives in `staffdb_v2.py`; the commands above are the
old-schema `staffdb.py`. See `references/rosetta.md` for a full index of
its tables and commands, `references/schema-v2.sql` for the exact SQL, and
`aide-core-skill-run-job/references/job-v2.md` for the cutover status.

## Decisions, requirements and sandbox calls (Job 81)

The tables `decisions`, `requirements` and `sandbox_calls` replace three TSV files. `scripts/tsvdb.py` reads and writes them; do not call it by hand, use `decisions.sh`, `requirements.sh` and `sandbox.sh`.
`requirements.tsv` stays in git as the export of `requirements`, and `requirements.sh import` loads it (the office). `decisions` is private and has no export.
`scripts/migrate_tsv.py --db COPY` loads the old files into a copy; `--apply` is only for the real database and keeps `*.migrated` backups. Tests set `AIDE_STATE_DIR` to a temporary folder (`scripts/test_tsvdb.py`).

