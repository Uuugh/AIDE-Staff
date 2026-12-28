# aide-workflow-hook

OpenCode plugin (Job 220). It makes the `aide-assistant` run its own workflow, so it cannot skip it by memory.
Other agents, and subagent sessions, are not touched.

## What it does

1. **Context hook** (`session.hook("context")`). Before every model call of an `aide-assistant` session, it adds to the
   last user message:
   - the workflow chain of `aide-assistant` (`workflow-tree.sh show aide-assistant`: the top file and its own steps, in number order, with the `[gate]` marks),
   - the open jobs (`run_job.py list`),
   - the line `Restate the request, then run the workflow step by step.`

   Why the last user message: a real run showed that text added to `system` does not reach the model
   of this provider. The model did see the text in the last user message.
2. **Tool hook** (`tool.hook("execute.before")`). For an `aide-assistant` session, it denies these shell commands.
   The denial text names the workflow step it comes from.
   - raw `git checkout`, `git switch`, `git reset`, `git stash`, `git branch -d` (also `-D`), `git worktree remove`,
     when the folder the command works in is the main checkout (see below) — step 2000,
   - `run_job.py dispatch` with `--model`, unless the last user message contains the word `model` — step 3 (R258),
   - `run_job.py dispatch` piped through `head`, `cut` or `grep` — step 3,
   - `run_job.py step_gate ... pass`, `judge` or `close` when the session has run no read or shell command since the last user message — step 4,
   - `commit.sh task merge` when the last user message does not contain the word `merge` — step 6.
3. **Factcheck extension point.** `factcheckText()` in `index.js` returns nothing today. The factcheck skill (Job 213,
   branch `task/factcheck`) is not on main. When it lands, its script output goes there.

## Main checkout, found at run time (R231)

No path is written into the hook. The folder a command works in is: the last `cd DIR` in the command (relative to the
session folder), or the `workdir` of the call, or the session folder. A folder is the main checkout when
`git rev-parse --git-dir` equals `--git-common-dir` (not a linked worktree) and the branch is `main`.
The office root is found from the plugin's own file location.

## What is enforced, and what is not

- Enforced: the rules above, for the shell tool (`shell`, or `bash` in older names), and the read count for the gate rule.
- Not enforced: that the check before a gate is about *this* job. The gate rule only needs one read or shell command
  in the session since the last user message. Reads are counted when the call starts, not when it succeeds.
- Not enforced: a command that changes the main checkout through another path (a script, `git -C PATH`, an editor).
  A `cd` inside a long command is only the last `cd` target; a check of every `cd` is not done.
- Not enforced: a subagent's commands (by design, the hook does not act on them).
- The hook cannot make the model run a skill. It can only inject text (the factcheck point above).

## Proof (real OpenCode runs, v2.5.1)

Run it with the script, which makes the two sessions and checks the log lines:

```
sh .agents/plugins/aide-workflow-hook/proof.sh
```

- It makes **2 sessions and 2 model calls per run** (one denial, one injection). The sessions are visible in the session list while the run goes.
- Cleanup runs on every exit (a `trap`): it deletes the sessions of that run with `opencode session delete`, then removes the scratch folder. Set `KEEP=1` to keep the sessions and logs.
- It loads this plugin through a scratch config (`OPENCODE_CONFIG`). The user's global config is not changed.

The first proof, done by hand before the script existed, made 11 sessions titled `job220-*` (ids listed in the job report). Those are not deleted by the script.

The log lines of the proof:

- Plugin loads: `loading plugin id=/home/aide/projects/AIDE-Staff-workflow-hook/.agents/plugins/aide-workflow-hook`.
- Context injected into the real session: `aide-workflow-hook: context injected into ses_... (2591 chars)`.
- Model sees the injected text: asked to quote the last line of the block and the first open-jobs line, it answered
  `Restate the request, then run the workflow step by step.` and `81 [running] model=claude-agent/sonnet Move TSV files into staff.db`.
- Real denial of `git checkout main` in the main checkout (the shell tool was called, the hook threw):
  `aide-workflow-hook: denied: workflow step 2000 (Do the work): raw git that changes the main checkout is not allowed; make a worktree with git worktree add -b task/NAME ../AIDE-Staff-NAME main and work there`
  and the model's tool result: `Error: aide-workflow-hook denied this command: ...`.

The other denials (`--model`, pipes, gate pass without a read, merge) are checked only by the fake-ctx test. They are not proven in a real run.

Lesson recorded: the tool is named `shell` in OpenCode v2.5.1. An earlier version that checked only `bash` never fired.

## Test (fake ctx, real temporary git checkouts, no model)

```
node .agents/plugins/aide-workflow-hook/test.mjs
node .agents/plugins/aide-workflow-hook/bad-input.mjs
```

`bad-input.mjs` runs 21 malformed-input cases (empty or odd commands, folders that are not git, null or missing event fields). It exits 0 when all pass.

This does not prove the hook loads. The real run above does.

## Install (manual, after review)

Not installed by this job. To load it for all sessions, add the plugin path to `plugins` in the user's `opencode.jsonc`,
as in the proof config:

```
{ "plugins": [ { "package": "/path/to/AIDE-Staff/.agents/plugins/aide-workflow-hook", "options": {} } ] }
```

Use the path of the main checkout, so the hook finds the scripts of this repo.
