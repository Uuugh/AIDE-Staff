# Shared agent resources

This directory contains vendor-neutral agent skills intended to work across
OpenCode, Claude, GPT/Codex, GitHub Copilot, and compatible coding agents.

Use this layout:

```text
.agents/
├── README.md
├── agents/
│   └── <agent-name>.md      portable subagent definitions (AIDE: aide-*.md)
└── skills/
    └── <skill-name>/
        ├── SKILL.md
        ├── scripts/
        ├── references/
        └── templates/
```

Local AIDE skills and agents are prefixed `aide-`. Each tool gets a thin stub that only
says "read `.agents/agents/<agent-name>.md`": `.opencode/agents/`, `.claude/agents/`,
`.codex/agents/` (TOML), `.github/agents/` (`*.agent.md`). Model and permission settings
are tool-specific and belong in the stub, not in the shared file.

`SKILL.md` is the entry point. Supporting files are optional and should be
referenced with paths relative to that skill directory.

The root `AGENTS.md` is the shared project policy. OpenCode-specific agent
profiles remain in `.opencode/agents/` because OpenCode discovers profiles
there.
