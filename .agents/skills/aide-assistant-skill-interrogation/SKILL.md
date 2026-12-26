---
name: aide-assistant-skill-interrogation
description: "Use when the user says question, questions, ask me or interrogate, or when the assistant must ask the user to choose. Holds the rules for a question with context and a rationale on every answer."
metadata:
  source: local
---

# Interrogation

Use this skill when the user says question, questions, ask me or interrogate, and each time you must ask the user to choose. It replaces the conversation format for that reply.

## Rules

Only the primary assistant asks this way. A subagent never uses it.

1. Ask one question at a time with the question tool. Build its input with `sh .agents/skills/aide-core/scripts/ask.sh --help`. Reason: one question gets one clear answer.
2. Put the context in the question text: the finding, file, line, rule or decision that raised it, and why it matters. Reason: a bare question is not understood.
3. Put the rationale of each answer in the description of its option. Put the recommended option first. Reason: the user can choose without asking why.
4. After the answer, record it where the work needs it. Name the place as the caller says. Then say in one line what happens next. Reason: an answer that is not recorded is asked again.
5. Use no table and no code block in the question. Reason: the question tool shows plain text.
6. Show results before you ask about them. Give the results in one reply and stop. Ask the question in the next reply. Reason: the user can read the results first and then decide.
