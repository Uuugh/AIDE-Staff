---
name: aide-assistant-skill-todo
description: "Use whenever a subagent works through a workflow, such as aide-manager, and when anyone assigns, reports, approves, rejects or shows progress of such a task or updates the to-do page. Gates the marked steps with scripts/todo.sh."
metadata:
  source: local
---

# AIDE to-do gate

The assistant assigns a task and approves each gate step. The subagent owns its workflow and reports each step. The assistant only watches progress and never defines or changes the workflow. Reason: the owner of a workflow keeps it correct.

Run `sh .agents/skills/aide-assistant-skill-todo/scripts/todo.sh COMMAND`. `--help` lists the commands.

## Subagent

A subagent reports its own step and reads status. It never gates.
- `report TASK STEP --note TEXT [--evidence PATH]`
- `status TASK`

## Assistant

The assistant gates steps with ok and reject.
- `assign`
- `load`
- `ok`
- `reject`
- `page`
- `next`
- `list`
- `add`
- `done`
- `reopen`
- `edit`
- `focus`
- `remove`
- `ack`
- `status`

## Workflow

1. Assistant: run `assign <task> <agent>`, then start the subagent with the task id.
2. Subagent: run `load <task> --file <file>` with the unchanged `workflow.txt` of your skill. Without one, write your workflow to a file. Send the steps to the assistant. The method is the same for every agent and skill.
3. Subagent: do one step, run `report <task> <step> --note "one line, 80 characters" --evidence <path>`. When it says `continue`, do the next step. When it says `wait`, return to the assistant and stop.
4. Assistant: for a gate step, check the evidence, then run `ok <task> <step>` or `reject <task> <step> --why <text>`.
5. Subagent: after an ok, do the next step. After a reject, repair the same step and report it again.
6. Either: run `status <task>`. If it shows the stale flag, the subagent runs `load` again and tells the assistant.
7. Either: run `page` to update the to-do web page. Every change above runs `page` itself; a failure is one warning. The open page reloads itself every 20 seconds when its text changed.

## The list

Change the to-do only with the script, never by hand. Reason: the script locks the list and keeps its format.

The list is the table `list_item` in the staff store (order, text, section, done). `staff-todo.md` is an output: every change writes it from the table, and the task blocks come from the task store. `todo.sh import-list` was the one-time import from the file; do not run it again. Reason: the table is the one source; the file only shows it.

- `list` shows the top items, open and done. `list -L 2` shows two levels, `list -L 1 5` one level under item 5, and `list 5` all of it. `--open` hides done lines.
- `next 3` shows the next three open top items, focused ones first. `next` alone shows the focused items, else the first open one.
- The order of the lines is the priority. Ids do not change and the page does not sort by id.
- `ack <id>...` takes done items only. It files the text, date and task records with the librarian (`review`, `aide-assistant`), then removes the items.
- Do not pipe the output through `head`; use `next N` or `list -L N`.
- `add <text> [--section <name>]`, `done <n>`, `reopen <n>`, `edit <n> <text>`, `focus <n>...` and `remove <n> --why <text>` change items.
- Every line has a number, for example `5.2`. Nested numbers follow the position, so read them again after `page`.
- Item numbers are stable ids. They are never renumbered or used again, so saved references stay correct.

## Workflow file

- A step is a line with no indent: an id, a space, a title. Examples: `1.1 Interview`, `2. Research`, `[ ] 1.2 Confirm`.
- An id is digits with optional dots. A single number needs a `.` or `)` after it.
- End the line of a step that needs the assistant's ok with ` [gate]`. Other steps continue without one. A file with no mark has no gate.
- All other lines are ignored. Steps run in file order, and each id occurs once.
- `load` again keeps the state of each step whose id and title did not change.

## Rules

- Each command is logged with the task and the evidence path. A subagent that runs ok or reject is breaking its workflow; report it. Reason: the skill is the boundary; the log is the record.
- Only the assistant runs `ok` and `reject`. Reason: a step approved by its own author is not checked.
- Do not remove a lock by hand. Reason: the next run frees a lock whose owner process is gone.
- Do not edit the store (staff.db) by hand. Reason: the scripts own it, write each change in one transaction and keep the history.
The store is `$AIDE_STATE_DIR/staff.db` (default `~/.local/state/aide`). `scripts/backup.sh` copies it (keeps 10, `AIDE_BACKUP_DIR`). `scripts/migrate-to-db.py DELIVERABLES` imports the old task files once; it is idempotent and keeps the old files. Reason: one file keeps every task, step and history line.
- `status` flags a task as stale when the loaded file changed or is gone. Reason: the agent then follows an old workflow.
- `page` does the work of the old `update.sh`. Do not run both at once. Reason: `update.sh` takes no lock.

## Place in the page

`page` puts the steps under the top-level to-do item with the task number. Else under the line with the agent name, else in a section "Tracked tasks".

## Helper health

`bash .agents/skills/aide-assistant-skill-todo/scripts/helpers.sh [--all]` lists running helper sessions (id, agent, state, idle minutes) and flags stall after 10 minutes without a message. It reads the OpenCode database read-only. Run it while helpers work.
