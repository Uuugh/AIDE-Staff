---
name: aide-core-skill-migrate
description: "Use whenever the user says run the migration, merge, import my old setup, or move my old data, and whenever ~/.local/state/aide/aide-merge-handoff.md exists. Merges a read-only copy of an old AIDE setup (sessions, config, agents, repos, artifacts, keys, compose) into this one, one topic at a time, with a backup first."
metadata:
  source: local
---

# Migrate an old setup

The installer already staged a read-only copy in `~/.local/state/aide/merge-staging/old` and wrote the pointer `~/.local/state/aide/aide-merge-handoff.md`. It imported only the logins and the config. You do the rest. `M` is `.agents/skills/aide-core-skill-migrate/scripts/`.
You run inside the container. You cannot stop your own service, so the user runs the DB swap on the host.

## Steps

1. Read the pointer file. Run `sh M/inventory.sh list`. Show the table, then stop and ask which topic first.
2. Make the backup: `sh M/backup.sh`. Give the zip path. Do nothing live before it exists.
3. Take one topic at a time. Compare the staged folder with the live one: `sh M/inventory.sh compare OLD LIVE`. Report: topic, material, list, recommendation, options. Ask each choice with `ask.sh` and the question tool.
4. Copy unique items with `compare ... --copy-unique`. Show each conflict and ask. Skip identical items.
5. Sessions: follow `references/sessions.md`. Other kinds: `references/other-kinds.md`.
6. At the end give the user one zip and one handoff (`~/projects/aide-before-merge-*.zip` and the pointer file). Ask whether to delete the staging. Delete it only when the user says yes.

## Rules

- Never overwrite or delete anything live without a fresh backup and the user's yes. Reason: one bad move broke AIDE before.
- Never edit the live DB while the service runs. Use the HTTP API, or the swap script on the host. Reason: the service holds the file open.
- Never print a secret value. Compare secrets by name and label, keep them byte-identical, `chmod 600`. Reason: logs and replies are stored.
- Give the user commands with real paths and no placeholders, each in its own code block. Reason: the user copies and does not edit.
- Verify each step (count, diff, request) and say what you could not check. Reason: a claim without a check is a guess.
- Agents, skills and rules belong in `~/projects/AIDE-Staff`, not in `staff`. Tell the user. Reason: `staff` is read only.
