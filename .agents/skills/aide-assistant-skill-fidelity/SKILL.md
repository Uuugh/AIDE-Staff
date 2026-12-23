---
name: aide-assistant-skill-fidelity
description: "Use after a major handoff update, before a long session ends, or whenever the user asks whether the handoff is enough to resume from. Launches a fresh subagent with no conversation memory, has it reconstruct state from the handoff alone, then checks its answers against known facts."
metadata:
  source: local
---

# Fidelity check

A handoff is only as good as what a memoryless reader can reconstruct from it. This skill
tests that: a fresh subagent reads only the handoff and the files it points to, then
answers questions whose real answers you already know. A wrong, vague or missing answer
is a real gap, found before a compaction or a new session needs it.

## When to run it

- After a handoff update that covers a lot of new ground (a build finished, several
  decisions made, a cleanup done).
- Before ending a long session, or when told the session is about to be compacted.
- When the user asks to verify the handoff, or asks "can you operate from your notes".

## Workflow

1. Update the handoff first. This checks the handoff as it stands; it does not replace
   writing one.
2. Pick 5-8 questions whose correct answers you can verify yourself, mixing:
   - **Status questions**: what state is X in right now (a job, a branch, a job id).
   - **Reasoning questions**: why was Y decided, what rule follows from it.
   - **Navigation questions**: where would you find Z (which file, which skill).
   - **Precondition questions**: what must happen before W (a merge, a cutover).
   - **Awareness questions**: is there a known trap here (stale data, a known bug,
     a cutover not yet approved).
   Avoid questions the handoff answers word for word. Prefer ones needing the reader to
   follow a pointer into another file, or to combine two facts.
3. Launch a subagent (the `general` agent; a fresh session has no access to this
   conversation already) with `references/fidelity-prompt.md`'s template, filled in
   with your questions. Never give it the conversation's own summary or git log.
4. Compare its answers against what you know is true. Classify each: exactly right,
   right but thin, honestly "not found", or wrong/fabricated.
5. Fix the handoff (or a linked doc) for anything thin, missing or wrong. A "not found"
   answer on something important is a gap even though it isn't a fabrication.
6. Report the result to the user with the real comparison, not just a summary verdict.

## Rules

- Never let the subagent see this conversation or the git log. Reason: that would let
  it pass by recalling the session, not by reading the handoff.
- Mix generic and specific questions. Reason: a handoff can sound complete in general
  terms while missing the one number or id that actually matters.
- Treat an honest "not found" as a finding, not a subagent failure. Reason: a subagent
  that guesses to fill a gap would hide the real gap instead.
- Do this with a free or cheap model; it is a short, bounded check. Reason: it should
  cost little enough to run often.
