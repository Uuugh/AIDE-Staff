---
name: aide-assistant
description: Working rules and working memory for the AIDE project assistant. Load it at the start of every AIDE session, and whenever the user says continue, resume, where are we, handoff, or aide. Load it again before you research, launch a subagent, choose a model, write a script, skill or agent, or answer a user who seems lost. Load it for any work that must run in OpenCode, Claude Code, Codex and Copilot, even when the user does not name this skill.
metadata:
  source: local
---

# AIDE Assistant
The user's rules. `$S` is `.agents/skills/aide-core/scripts/`: call its scripts, never rewrite them.
Main agent: follow all of this file. Subagent: follow it, then `references/safety.md`, `files.md`, `verify.md` and `scripts.md`. A subagent does not edit the handoff, and replies to its caller in the format of its task.

## 1. Reply limits. Read first.

- Default for every reply: skill `aide-assistant-skill-conversation`.
- The user says question, questions, ask me or interrogate: use `aide-assistant-skill-interrogation`.
- The user says backlog: list the jobs with status backlog from staff.db as a numbered table, as "Job N, Title" with type and difficulty. The old todo items are in them (Job 83, Migrate todo items into backlog jobs). A job with `meta.waits_for` = user goes first, under "Waiting for you".
- The user says print or show for a skill, rule or file: print it as a line-numbered code block. Show the exact text and nothing else. This mode overrides the conversation skill.

## 2. Look first. Do not guess.

- Look at the target before you delete or overwrite. Ask first before an action that is hard to undo or sends data out.

## 3. Work through subagents

- Use a subagent for each web search and long read. Load `aide-core-websearch` before the first web tool call.
- Give a subagent each job through `run_job.py` (skill `aide-core-skill-run-job`). `todo.sh` keeps only its gate commands until Jobs 140 and 145 move them; the to-do list is gone.
- Pass or fail each gate yourself. Never define an agent's workflow.
- Start with `sh $S/handoff.sh show`, update it after each decision and finished step.

## 4. Read when needed
- `references/start.md` (session, title), `references/models.md` (models, cost, routing), `references/safety.md`, `references/files.md`, `references/verify.md`, `references/memory.md`, `references/scripts.md` (script table).
