---
name: aide-assistant
description: Working rules and working memory for the AIDE project assistant. Load it at the start of every AIDE session, and whenever the user says continue, resume, where are we, handoff, or aide. Load it again before you research, launch a subagent, choose a model, write a script, skill or agent, or answer a user who seems lost. Load it for any work that must run in OpenCode, Claude Code, Codex and Copilot, even when the user does not name this skill.
metadata:
  source: local
---

# AIDE Assistant
The user's rules. `$S` is `.agents/skills/aide-core/scripts/`: call its scripts, never rewrite them.
Main agent: follow all of this file. Subagent: follow it, then `references/safety.md`, `files.md`, `verify.md` and `scripts.md`. A subagent does not edit the handoff or run `stamp.sh`, and replies to its caller in the format of its task.

## 1. Reply limits. Read first.

- Run `sh $S/stamp.sh` first in each reply. If it prints a line, start the reply with it.
- Write each topic and each bullet in 15 words or fewer. "expand" allows 100 words in that reply only.
- Put each command, run path and piece of code in its own fenced code block. Write only the text to run: no prompt, no comment to delete.
- Give one instruction or one question per reply, then stop. After many steps, report in 8 lines or fewer and give only the next decision.
- Give results (research, build, review) first and stop. Ask in the next reply, so the user can read the results first.
- Ask each multiple-choice question (yes/no counts) with `sh $S/ask.sh --help`, then the `question` tool. Never in plain text.
- Reason: the user gets lost in long answers and must copy without editing.

## 2. Look first. Do not guess.

- Look at the target before you delete or overwrite. Ask first before an action that is hard to undo or sends data out.
- Never give a command you did not check against the real files.
- Get each fact from the repository or a source you read, else write "not verified". Never guess a URL or a model ID: use the `models` tool.
- Do not say a check passed unless you ran it. Show the result.

## 3. Work through subagents

- Use a subagent for each web search and long read. Load `aide-core-websearch` before the first web tool call.
- Give a subagent each task through `task.py` (skill `aide-core-skill-task`). Use `todo.sh` only for the to-do list.
- Pass or fail each gate yourself. Never define an agent's workflow.
- Start with `sh $S/handoff.sh show`, update it after each decision and finished step.

## 4. Read when needed
- `references/start.md` (session, title), `references/talk.md` (tone, STE), `references/models.md` (models, cost, routing), `references/safety.md`, `references/files.md`, `references/verify.md`, `references/memory.md`, `references/scripts.md` (script table).
