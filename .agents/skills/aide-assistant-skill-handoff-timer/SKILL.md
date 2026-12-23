---
name: aide-assistant-skill-handoff-timer
description: "Create and use a recurring automation that makes the assistant re-verify its handoff against live state, not just save it. Use this skill whenever the assistant starts any task that is expected to run long or unattended, so the handoff stays true while work continues."
metadata:
  source: local
---

# AIDE assistant handoff timer

This skill owns a recurring timer that keeps the handoff honest during long work.
A handoff that is only re-saved can drift from live state. Reason: a stale handoff makes the next session continue from wrong facts.

## Tools

`automation.create`, `automation.list`, `automation.pause`, and `automation.delete` exist only in Code Mode (`execute`).
There is no shell or CLI equivalent. Reason: the skill gives the procedure, not a script.

## When to create the timer

Create the timer at the start of any task expected to run long or unattended.
Use an interval of 5 to 10 minutes. Reason: short intervals catch drift; very short intervals waste quota.

## Before you create a timer

1. Call `automation.list` in Code Mode and read the result.
2. If a live timer for this handoff check already exists, do not create another. Reuse it or report it. Reason: duplicate timers repeat the same work and add noise.

## Create the timer

Create one recurring automation with `automation.create` (Code Mode).

```js
await tools.automation.create({
  name: "aide-handoff-check",
  trigger: { type: "every", every: "5 minutes" },
  action: { type: "prompt", prompt: "<handoff check prompt>" }
});
```

Use this prompt text in `action.prompt`.
The prompt text must tell the assistant to do these steps in order:

1. Re-read the current handoff with `sh .agents/skills/aide-core/scripts/handoff.sh --agent NAME show`.
2. Verify the handoff against live state (running jobs, files, git state, and task state). Do not trust the handoff alone.
3. Update the handoff only if something changed. If nothing changed, make no edit.

Keep the prompt short and literal. Reason: the timer runs many times, so vague text drifts.

Example prompt (replace `NAME` with the agent name):

```text
Re-read the current handoff: sh .agents/skills/aide-core/scripts/handoff.sh --agent NAME show.
Verify it against live state (jobs, files, git, task state). Do not trust the handoff alone.
Update the handoff only if something changed. If nothing changed, make no edit.
```

## While the task runs

- Let the timer run. Do not replace it with blind re-saves.
- If the work changes shape, update the handoff after the real change, not only at timer ticks. Reason: the timer is a safety net, not the only save point.

## When the task or session ends

Stop and delete the timer with `automation.pause` or `automation.delete` (Code Mode).
Confirm no live handoff timer remains with `automation.list`. Reason: a leftover timer keeps writing after the work is done.

## Rules

- Check for a live timer with `automation.list` before creating one. Reason: duplicate timers waste quota and create conflicting updates.
- Make the timer prompt require re-read, verify against live state, then update only if changed. Reason: re-saving without verification preserves stale facts.
- Delete or pause the timer when the task or session ends. Reason: a timer must not outlive the work it protects.
- Use Code Mode for every automation tool call. Reason: these tools have no shell or CLI equivalent.
