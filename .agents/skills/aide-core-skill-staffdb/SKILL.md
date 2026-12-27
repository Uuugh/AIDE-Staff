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

## Import of the TSV files (Job 81)

`scripts/import_tsv.py` copies `decisions.tsv`, `requirements.tsv` and `sandbox-calls.tsv` into staff.db as the tables `decisions`, `requirements` and `sandbox_calls`. The columns are the header row of each file, all text, the rows as in the file. It drops and makes only these three tables in one transaction, prints the row counts, and gives the same result when run twice. It changes no TSV file. The TSV files stay the source until a later job moves the readers. Test: `scripts/test_import_tsv.py`.
