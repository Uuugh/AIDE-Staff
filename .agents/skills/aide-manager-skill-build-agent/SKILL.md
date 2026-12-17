---
name: aide-manager-skill-build-agent
description: "Use when the user asks to create, build, change, fix, clean or test an AIDE agent or its tool stubs. Load aide-manager-skill-build first. Holds what differs for agents, the templates, stubs.sh and lint-agents.sh."
metadata:
  source: local
---

# Build an agent

Start with the parent: `aide-manager-skill-build`. Below are the agent differences.

## Steps

1. Ask for the name, what the agent does, who calls it, the mode, the tools, and the limits.
2. Run `sh /workspace/.agents/skills/aide-manager-skill-build/scripts/scaffold.sh [--mode MODE] agent NAME "DESCRIPTION"`. It also creates the four stubs.
3. To add missing stubs, run `sh /workspace/.agents/skills/aide-manager-skill-build-agent/scripts/stubs.sh NAME` (or `--all`).
4. For a main agent, run `sh /workspace/.agents/skills/aide-core/scripts/handoff.sh --agent NAME init`.

## Rules

- Put an agent in `/workspace/.agents/agents/aide-NAME.md`. The stubs for OpenCode, Claude Code, Codex and Copilot point to it. Reason: each tool looks for the file in one known place.
- Keep the agent file thin and point it to skills. Reason: a skill can be shared and an agent file cannot.
- Do not write a stub by hand. Reason: the script and templates give the same stubs each time.
- Put model and permission settings in a stub, not in the agent file. Reason: the agent file is shared, and the settings differ in each tool.
- For one agent, run `sh /workspace/.agents/skills/aide-manager-skill-build-agent/scripts/lint-agents.sh NAME`. Reason: it checks the file, its stubs and its handoff.

## Workflow file

`workflow.txt` in this folder holds the steps of this kind of task.

1. At the start, send workflow.txt unchanged: `todo.sh load TASK --file /workspace/.agents/skills/aide-manager-skill-build-agent/workflow.txt`. Reason: the script then compares against the real source file.

