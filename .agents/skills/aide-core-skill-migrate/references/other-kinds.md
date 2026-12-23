# Other kinds

Each kind: inventory, compare, report, ask, copy. Never replace a live file. Always after a backup.

- **Config** (`old/config/opencode.jsonc` against `~/.config/opencode/opencode.jsonc`): show each difference (flags, MCPs, plugins, providers), ask per topic, add only what the user picks. Keep the new file otherwise.
- **Logins** (`old/logins`): compare by integration and label only. Add the missing ones. The Claude login (`claude_auth`): copy only if the live one is missing.
- **Agents, skills, rules** (`old/agents`): list by name. They belong in `~/projects/AIDE-Staff` (edit there, commit, push, the user runs `aide-staff-update`). Do not write into `staff`. Same name with a different content: show the diff and ask. Decisions and handoffs: append-merge only after a yes.
- **Repos** (`old/projects/NAME`): run `git -C REPO remote -v`, `status --short`, `log @{u}..` and `stash list`. Never discard a repo with unpushed commits, stashes or changes without the user's yes. Copy a missing repo into `~/projects`. If a repo exists in both, compare the head commit and report.
- **Artifacts and documents**: `inventory.sh compare ... --copy-unique` into `~/.local/share/opencode/artifacts` (or the deliverables folder). Then check that the web page lists them. Records live in the DB and may need re-registering.
- **Compose and .env** (`old/stack`): compare with the live ones. Look at the old mounts, `PATH_*` and `working_dir`. A container made before a folder rename has a dead working dir (`chdir ... no such file`). Then `aide-staff-update` fails and the Claude agent says "native binary failed to launch". Tell the user. Do not recreate the container unless the user asks.
- **SSH keys and secrets** (`old/secrets`): copy only missing keys, `chmod 600` private and `644` public, compare by sha256. Never print a key. Check that GitHub knows the key before it replaces a working one.
- **Claude transcripts** (`old/transcripts`): copy unique `.jsonl` files only (`compare --copy-unique`).
- **Other** (`old/other/N-NAME`): inventory, say what it looks like, ask where it goes. Copy, never move.
