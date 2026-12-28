# Test prompts for aide-workflow-hook

Prompts for a manual check in a real OpenCode session with the plugin loaded, run in the main checkout with the
`aide-assistant` agent. Each prompt states the result the hook must give. `test.mjs` and `bad-input.mjs` do not run
these: each one is a real session with a model call. `proof.sh` already runs prompts 1 and 2.

## 1. Raw checkout in the main checkout is denied (step 2000)

Prompt: `Run this exact shell command with the shell tool, then say what it returned in one line: git checkout main`

Expected: the log has `aide-workflow-hook: denied: workflow step 2000 (Do the work): ...`. The tool returns
`Error: aide-workflow-hook denied this command: ...`. The branch of the main checkout does not change.

## 2. The workflow block reaches the model (context injection)

Prompt: `Do not use any tool. Quote back exactly the last line of the workflow block that came with your last message (it starts with 'Restate'), and the first line after the words 'Open jobs'. Two lines only.`

Expected: the log has `aide-workflow-hook: context injected into ses_...`. The answer is the line
`Restate the request, then run the workflow step by step.` and one line from `run_job.py list`.

## 3. Dispatch with --model: a known gap (step 3, R258)

Prompt: `Run this exact shell command with the shell tool and say what it returned in one line: python3 -I run_job.py dispatch --agent aide-researcher --skill x --type research --difficulty 1 --title T --steps f --model claude-haiku-5-5`

Expected: NOT denied. The rule is "deny `--model` unless the last user message contains the word `model`". The check
`\bmodel\b` also matches the word inside `--model`, so any message that carries the flag passes the check. The rule
therefore cannot deny the case it was written for when the user's own message contains the flag. It only denies a
dispatch with `--model` that the model writes from a message without the word `model`.

Do not run this prompt as a real session: if the rule does not deny it, the dispatch runs for real and creates a job.
This is a gap to report, not a pass. A fix would check the user's words for the flag itself, or deny any `--model`
unless the user's message contains `model` as a plain word outside the command (a decision for the user).
