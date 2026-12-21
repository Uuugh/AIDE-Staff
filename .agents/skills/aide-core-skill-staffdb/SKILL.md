---
name: aide-core-skill-staffdb
description: "Use whenever you read or edit a task in staff.db, or clear a task from the dashboard. Runs scripts/staffdb.py, which allows only valid changes."
metadata:
  source: local
---

# staff.db

Run `python3 -I .agents/skills/aide-core-skill-staffdb/scripts/staffdb.py COMMAND`.

| Command | What it does |
|---|---|
| `read [TASK]` | Shows open tasks, or one task with its subtasks. |
| `edit TASK title\|type\|difficulty VALUE` | Changes one field. |
| `clear TASK`, `unclear TASK` | Hides or shows the task on the dashboard. No task data changes. |

`dispatch` (skill aide-core-skill-task) writes new tasks.

## Rules

- Do not edit staff.db by hand or with SQL. Reason: the scripts keep the order, the gates and the history.

The agreed workflow and names are in `references/design.md`.
