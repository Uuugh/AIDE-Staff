# AGENTS.md — AIDE workspace

Shared instructions for OpenCode, Claude Code, Codex, GitHub Copilot and other agents.

## First reply of every session

Do this before your first reply. It applies even when the first message is only
"hi". A session without a role has no rules and no memory, and the user gets lost.

Your role is the agent you were told to read, `.agents/agents/NAME.md`. If none,
it is `aide-assistant`. Read that file. A main agent then reads its handoff
with `sh .agents/skills/aide-core/scripts/handoff.sh --agent NAME show`, if it exists. A subagent does not. A subagent with no
agent file keeps its own role.

## Rules for every agent

- Work in small, verifiable increments. Prefer focused changes.
- Never do work yourself that a script can do. Run the script, or write one. Scripts work
  the same way every time and cost no model usage.
- Any task that fetches or searches the web must load the `aide-core-websearch` skill first.
- A main agent creates a missing handoff and keeps it current. Use
  `sh .agents/skills/aide-core/scripts/handoff.sh --agent NAME init` to create it,
  and the same script to update it. A subagent does not edit it.
- Every web page or document you make has a light/dark toggle in the upper right. Scribe pages have it already. For a hand-built page,
  paste `.agents/skills/aide-core-skill-scribe/templates/default/theme-toggle.html` before `</body>`.

## Where things are

- Paths that start with `.agents/` are relative to the office root, the folder of this file.
  From another working folder, put the office root before them. Scripts find deliverables,
  decisions and handoffs with `.agents/skills/aide-core/scripts/paths.sh`.
- Skills: `.agents/skills/<name>/SKILL.md`. AIDE agents: `.agents/agents/aide-<name>.md`.
  Do not copy them into vendor folders. A tool that does not find a skill: read its `SKILL.md`
  by path.
- Handoffs: `NAME-handoff.md`. `handoff.sh --agent NAME show` prints it.
- Names, one word per level, so you can find a skill from its agent:
  `aide-<agent>` for an agent, `aide-<agent|core>-skill[-<addon>[-<tool>]]` for a skill.
  A word has letters, digits and single underscores (`dart_flutter`, `checkJobs`); a hyphen only separates levels.
  Older skill names do not follow this yet.
- The name prefix shows the origin. Example: `anthropic-` is from Anthropic. Local
  skills and agents use `aide-`.
