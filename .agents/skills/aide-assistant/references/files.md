# Name and place files

- Every local skill and agent has the prefix `aide-`.
- Skills are in `.agents/skills/aide-NAME/`. Agents are in `.agents/agents/aide-NAME.md`. Stub folders start at the office root, the folder that holds `AGENTS.md`.
- Each tool has a thin stub that points to the agent file: `.opencode/agents/`, `.claude/agents/`, `.codex/agents/` (TOML), and `.github/agents/` (`*.agent.md`). Put model and permission settings in the stub.
- Folders that start with a dot can be hidden in a file browser. Tell the user when a path is hidden.
