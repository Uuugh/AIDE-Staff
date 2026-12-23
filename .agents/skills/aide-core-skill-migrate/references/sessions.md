# Sessions and the database

`S` is `python3 -I M/sessions.py`. It reads the password from `$OPENCODE_PASSWORD`, else from `~/.config/opencode/service.json` or `~/.local/state/opencode/service.json`, and the port from service.json. `opencode api` fails when service.json moved: use this HTTP script. The API lists newest first, at most 200 per page. The script pages for you.

## 1. Find the source

- Old DB in staging: work on a copy. Run `pragma integrity_check` on it, read only. It may be corrupt or truncated.
- If the check passes: serve the copy in a sandbox, then export. The sandbox uses new XDG folders and `opencode serve --port N`. `verify-db.sh` shows how. Then run `S export DIR --base http://127.0.0.1:N`.
- If it fails: use saved JSON exports `ses_*.json` ({info, messages, location}) from staging. If there are none, recover raw rows with `sqlite3 .recover` into a new file, then retry.

## 2. Import through the running service

1. Back up first (`backup.sh`). Run `S count`, to know the base number.
2. `S import DIR`. It sends parents first, repairs old-format parts, and prints `imported`, `skipped`, `partial`, `failed`.
3. A 409 means the session exists, so it is skipped. `PARTIAL id n < m` means the live one has fewer messages. After a fresh backup run `S delete ID`, then `S import DIR` again. A parent's delete deletes its children, so they come back with the second import.
4. A `FAILED` line shows the service message. Fix the cause in the JSON copy, not in the staging.

Old-format fixes done by the script:

- Only text, reasoning and tool parts stay.
- Tool parts get an id, a name and a non-empty state.content.
- Assistant messages get an agent and a model. They also get a finish value from the enum and a string rawFinish.
- Every message and part gets time.created.

## 3. Session folders

Old sessions point to the old office folder and to the old workspace folder. Rewrite them in a copy of the live DB, never in the live one. The last arguments are the old folders. Check which ones the old sessions use and list each one:

```
python3 -I M/prepare-merge.py ~/.local/share/opencode/opencode.db OLD_DB ~/.local/state/aide/merge-staging/merged.db /home/aide/staff auto /home/aide/office
```

It also adds the credential rows the live DB lacks, matched by integration and label, and prints no values. It runs the integrity check and ends with the line `READY` or `NOT READY`. Pass an empty string as OLD_DB when no logins are needed.

## 4. Test, then swap

1. Run `sh M/verify-db.sh ~/.local/state/aide/merge-staging/merged.db --prompt`. It serves the copy on another port with separate XDG folders. It reads a session and sends one test prompt. Go on only when it ends with `PASS`.
2. Run `hostname`. It is the container id, and docker accepts it. Give the user these two commands, one per reply, with the real id in place of `ID`. The dry run changes nothing.

```
docker cp ID:/home/aide/staff/.agents/skills/aide-core-skill-migrate/scripts/swap-db.sh /tmp/swap-db.sh && sh /tmp/swap-db.sh --dry-run ID
```

```
sh /tmp/swap-db.sh ID
```

3. The script finds the host folders itself and keeps `opencode.db.bak-TIME`. It stops the container, installs the copy and starts it again. It checks the session count and puts the old DB back by itself on failure. It prints the undo line.
4. After the swap run `S count` and open one imported session.
