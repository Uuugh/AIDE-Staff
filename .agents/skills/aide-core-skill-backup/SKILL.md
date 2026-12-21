---
name: aide-core-skill-backup
description: "Use to back up or restore AIDE core state: handoffs, the staff database, agent and skill files, and config without secrets. Run it daily, after each merge to main, and before any import or migration. scripts/backup.sh writes one dated zip. scripts/restore.sh checks it and restores only with --apply."
metadata:
  source: local
---

# AIDE core backup

The backup is one dated zip. It holds the state that AIDE cannot rebuild from git.
Run the scripts with `sh .agents/skills/aide-core-skill-backup/scripts/NAME.sh`.

## When to run

1. Run `backup.sh` once a day. Reason: a daily copy limits the loss from a bad write.
2. Run `backup.sh` after each merge to main. Reason: the zip then matches the code that was merged.
3. Run `backup.sh` before any import or migration. Reason: a failed import can then be undone.
4. Run `test-backup.sh` after a change to a script. Reason: a broken backup is found before it is needed.

## Contents

- `handoffs/`: each `*handoff*.md` in the state folder.
- `db/`: one `staff-<time>.db` snapshot from `staffdb.py backup`.
- `agents/`: each agent file in `.agents/agents/`, without handoffs.
- `skills/`: each file in `.agents/skills/`, without excluded names.
- `config/`: `AGENTS.md` and the `.conf`, `.toml`, `.json`, `.yaml` and `.yml` files in `.agents/`.
- `MANIFEST.sha256`: one sha256 line for each file above.

## Exclusions

- Never copy `staff.db`, `-wal` or `-shm` files. Reason: a live copy of a busy sqlite file can be corrupt.
- Never copy `.env` files. Reason: they hold secrets, and a zip spreads them.
- Never copy a file whose name holds `key`, `token`, `secret`, `password` or `credential`. Reason: key and token files must stay out of backups.
- Never copy `.pem`, `.p12`, `.pfx`, `.kdbx` or `id_*` files. Reason: these are keys or key stores.
- Skip a file whose name matches a rule above. Reason: a name rule is simple, and it fails safe.

## Run a backup

1. Run `sh scripts/backup.sh --dry-run`. Read the list. Reason: a dry run shows the set without writing.
2. Run `sh scripts/backup.sh`. It prints the zip path. Reason: one command writes one zip.
3. The zip goes to `$AIDE_BACKUP_DIR`, default `$HOME/projects/backups`. Reason: the folder is outside the office.

## Restore

1. Run `sh scripts/restore.sh ZIP FOLDER`. The folder must be new or empty. Reason: nothing live changes yet.
2. Read the plan. It lists each file and its target. Reason: you see the effect before any copy.
3. Run `sh scripts/restore.sh --apply ZIP FOLDER` only when the plan is right. Reason: `--apply` is the only copy step.
4. `--apply` refuses if any target exists. Reason: an existing file is never overwritten.
5. Restore the database by hand. Stop the writers, then copy `db/staff-*.db` over `staff.db`. Reason: a live swap can corrupt a running database.

## Checks

- `restore.sh` fails if any sha256 differs, or if a file is missing from the manifest. Reason: a changed zip must not restore.
- `restore.sh` refuses a zip path with `..` or a leading `/`. Reason: such a path could write outside the restore folder.
- `test-backup.sh` runs both scripts on a fixture folder. Reason: the test never touches live state.

## Limits

- The backup does not include the decisions log or the board. Reason: they are outside this skill's scope.
- A name rule can miss a secret in a file with a neutral name. Reason: the scripts do not read file contents.
