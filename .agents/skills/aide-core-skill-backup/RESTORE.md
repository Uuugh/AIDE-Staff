# Restore AIDE from an aide-full archive

This file is also inside every archive. One script puts everything back.

## Run

1. Stop OpenCode and the staff tools. The script refuses while a database is open.
2. Check the plan (changes nothing):
   ```
   sh ~/projects/AIDE-Staff/.agents/skills/aide-core-skill-backup/scripts/restore-full.sh
   ```
   With no archive path, it uses the newest `aide-full-*` in `~/projects/backups`. Give a path to pick another one.
3. Restore everything:
   ```
   sh ~/projects/AIDE-Staff/.agents/skills/aide-core-skill-backup/scripts/restore-full.sh --apply
   ```
   For an encrypted archive, gpg asks for its passphrase.

## What it replaces

- The office core (agents, skills, handoffs, config): through `restore.sh --replace`. Identical files are skipped.
- `staff.db` and `opencode.db`: replaced, with their `-wal` and `-shm` files removed.
- `~/.ssh`, `~/.config/opencode`, `~/.local/state/opencode/opencode-quota`, `~/.claude/.credentials.json`: each folder or file is replaced by the archive's copy.

Nothing is kept as a copy. Run step 2 first if you want to see what will change.

## Not in the archive

- The stack's `.env` and secrets folder (on the host). Copy them from the host if the stack is reinstalled.
- Anything written after the archive was made.

## Check afterwards

- SSH: `ssh -T git@github.com` (or your git host).
- Providers: start OpenCode and open the provider list.
- MCP servers: `/mcps` in OpenCode. Reconnect any that do not connect.

## If it fails

- `OpenCode still has ... open`: stop OpenCode, then run again.
- `decryption failed`: wrong passphrase or a damaged archive.
- `sha256 ... does not match`: the archive copy is damaged. Copy it again.

## Secrets

The archive holds SSH keys, provider logins and MCP settings. Keep it on your server only.
