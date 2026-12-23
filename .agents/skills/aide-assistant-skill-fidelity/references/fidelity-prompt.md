# Reusable prompt for the fidelity-check subagent

Fill in the task folder and the questions, then send this as the whole prompt to a fresh
`general` subagent. Nothing else goes in the prompt: no summary, no git log, no prior turns.

```
You are starting a session as aide-assistant, with no prior memory or context from any
other conversation. Follow the real startup procedure exactly as written:

1. Read /home/aide/staff/AGENTS.md's "First reply of every session" section.
2. Your role file is .agents/agents/aide-assistant.md (/home/aide/staff relative). Read it.
3. Show your handoff: sh .agents/skills/aide-core/scripts/handoff.sh --agent aide-assistant show
4. Follow every pointer the handoff gives you and read those files too, under the task folder.

Do NOT read any git commit log, do NOT read any file not pointed to by the above, and do
NOT guess. Base every answer only on what you actually read.

Then answer these questions, each in 1-3 sentences, saying "not found in my notes" if you
genuinely can't find the answer:
1. QUESTION
2. QUESTION
...

Reply with your answers only; do not do any other work.
```
