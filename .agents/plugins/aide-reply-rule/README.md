# aide-reply-rule

OpenCode plugin. It adds a one-line reply reminder to every model request.
When a session goes idle it runs the reply checker on the last reply, logs a
`reply_rule` row to `job_history`, and sends up to `MAX_CORRECTIONS` corrections per user message.

## No reply checker exists today

The old checker `.agents/skills/aide-assistant/scripts/reply-check.sh` was deleted in
commit cf57288 (Job 84). It checked rules that no longer exist. Nothing replaced it.
The lint check `conversation-ste.sh` only checks that the conversation skill names ASD-STE100.

So the plugin fails loudly: a missing checker, or one that exits with a code other than 0 or 1,
writes a line to stderr and an `error` row to `job_history`. It never counts as "no problems".
Set `AIDE_REPLY_CHECK` to a checker path to override the default.

A new checker needs this:

- It reads one reply on stdin, prints one problem per line, exits 0 for a clean reply and 1 for problems.
- It checks the rules of `aide-assistant-skill-conversation` that a script can check:
  rule 2 (one Markdown table), 3 (header), 4 (title row), 5 (fact rows), 6 (options),
  10 (20 words or fewer per cell) and 11 (job and task names).
- Rules 1, 7, 8, 9 and 12 need judgment and stay out of the script.
- It has its own tests. It is a separate job.

## What a real OpenCode run still needs

The test uses a fake `ctx`. The context hook has not run in a real OpenCode. Before the plugin is trusted, a run must show:

- The plugin loads: `setup(ctx)` is called with the real `ctx.session.hook`, `context` and `prompt`.
- The `context` hook adds the reminder to the real system prompt, with the `SystemPart` shape.
- The `experimental.idle` hook fires, and `ctx.session.context` returns messages of the shape that `lastReplyText` reads.
- `ctx.session.prompt` with `delivery: "queue"` and `metadata` sends the correction.
- A real checker exists (see above).

Install is the user's call. This job did not install it.

## Test (no model, temporary DB)

```
node .agents/plugins/aide-reply-rule/test.mjs
```

## Install (manual, after review)

```
mkdir -p ~/.config/opencode/plugins
ln -s "$PWD/.agents/plugins/aide-reply-rule" ~/.config/opencode/plugins/aide-reply-rule
```

Use a symlink so the plugin finds the checker and `staffdb_v2.py` in this repo.
