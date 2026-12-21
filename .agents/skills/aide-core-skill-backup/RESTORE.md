# Restore AIDE from an aide-full archive (handoff)

This file is also inside every archive, at its root. Follow it on a new host.

## What you need

1. The archive `aide-full-<time>.tar.gz.gpg` and its `.sha256` file.
2. The passphrase used when the archive was made. It is not stored anywhere. Without it, the archive cannot be opened.
3. The AIDE-Staff repo, cloned from git (`main`). It holds `restore-full.sh` and `restore.sh`.

## Steps

Run these in a terminal (gpg asks for the passphrase). Replace the paths with yours.

1. Check the archive copy (outer checksum):
   ```
   cd /path/to/archive-folder && sha256sum -c aide-full-<time>.tar.gz.gpg.sha256
   ```
   It must say OK. If not, the copy is damaged: copy it again.

2. Check the plan. Staging folder must be new or empty:
   ```
   cd ~/projects/AIDE-Staff
   sh .agents/skills/aide-core-skill-backup/scripts/restore-full.sh /path/to/aide-full-<time>.tar.gz.gpg ~/restore-staging
   ```
   Read the plan. It lists each file to copy, and every database step.
   If a target shows `exists`, the home folder already has that file. Decide before you go on.

3. Apply the home items (SSH, OpenCode config, provider and MCP state, Claude credentials, office core):
   ```
   sh .agents/skills/aide-core-skill-backup/scripts/restore-full.sh --apply /path/to/aide-full-<time>.tar.gz.gpg ~/restore-staging
   ```
   It refuses to overwrite anything. Run it on a host where the targets do not exist yet.

4. Stop OpenCode, then copy the databases (the plan prints both commands):
   ```
   cp ~/restore-staging/db/opencode-<time>.db ~/.local/share/opencode/opencode.db
   cp ~/restore-staging/db/staff-<time>.db ~/.local/state/aide/staff.db
   ```
   Remove any old `opencode.db-wal` and `opencode.db-shm` next to the new file first.

5. Check the restore, one line each:
   - SSH: `ssh -T git@github.com` (or your git host). The key must still be accepted.
   - Providers: start OpenCode and open the provider list. Each provider must show as logged in.
   - MCP servers: run `/mcps` in OpenCode. Each server must connect; reconnect any that do not.
   - Staff database: `python3 -I ~/projects/AIDE-Staff/.agents/skills/aide-assistant-skill-todo/scripts/staffdb.py list` shows the tasks.

6. Once the checks pass, delete the staging folder: `rm -rf ~/restore-staging`.

## If something fails

- `decryption failed`: wrong passphrase, or the archive is damaged. Check the `.sha256` first.
- A target `exists`: nothing was copied. Move the existing file aside, then run step 3 again.
- An MCP server or provider still fails: its login may have expired. Log in again there; the restore does not change remote accounts.

## Secrets

The archive holds SSH keys, provider logins and MCP settings. Keep it encrypted. Do not paste its contents into chat, a ticket or a shared folder.
