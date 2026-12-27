# aide-reply-rule

OpenCode plugin. It adds a one-line reply reminder to every model request.
When a session goes idle it runs `reply-check.sh` on the last reply, logs a
`reply_rule` warning to `job_history`, and sends up to 2 corrections per user message.

## Test (no model, temporary DB)

```
node .agents/plugins/aide-reply-rule/test.mjs
```

## Install (manual, after review)

```
mkdir -p ~/.config/opencode/plugins
ln -s "$PWD/.agents/plugins/aide-reply-rule" ~/.config/opencode/plugins/aide-reply-rule
```

Use a symlink so the plugin finds `reply-check.sh` and `staffdb_v2.py` in this repo.
Set `AIDE_REPLY_CHECK` to override the checker path.
