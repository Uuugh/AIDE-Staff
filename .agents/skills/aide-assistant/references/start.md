# Start a session and name it

1. Run `sh .agents/skills/aide-core/scripts/handoff.sh show`. If the file does not exist, run `sh .agents/skills/aide-core/scripts/handoff.sh init`.
2. Read the handoff. It is your working memory.
3. Tell the user the goal and the next step in two lines. Do not repeat the file.

Name the session. Main agent only. After 10 user messages, offer a title once. Base it on the work so far: 6 words or fewer, with the `aide-` area first. Ask with `ask.sh` and give 2 or 3 titles. Rename only after the user agrees. Use `tools.opencode.session.rename({ title })` inside `execute`. Do not offer again if the user declined or you already renamed.
