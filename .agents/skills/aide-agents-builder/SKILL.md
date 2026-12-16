---
name: aide-agents-builder
description: "Use when the user asks to create, build, change or fix an AIDE agent or its tool stubs. Gives the procedure: read the agent requirements, ask the user, build with scaffold.sh and stubs.sh, lint, test."
metadata:
  source: local
---

# Agents builder

Procedure for agent and stub work. It holds no rules. Get them from `requirements.sh` at run time.

## Steps

1. Run `sh /workspace/.agents/skills/aide-requirements/scripts/requirements.sh list --for agent`. Read all of it before you build.
2. Ask questions one at a time: build each with `aide-core/scripts/ask.sh`, send it with the question tool.
3. Ask for the name, what the agent does, who calls it, the mode, the tools, and the limits.
4. Do not build on a guess. Ask again.
5. Build with `sh /workspace/.agents/skills/aide-manage-common/scripts/scaffold.sh [--mode MODE] agent NAME "DESCRIPTION"`. It calls `stubs.sh` for the four stubs. Fill only the TODO-AIDE fields.
6. To add missing stubs for an existing agent, run `sh /workspace/.agents/skills/aide-manage-agent/scripts/stubs.sh NAME`.
7. For a main agent, create its handoff with `sh /workspace/.agents/skills/aide-core/scripts/handoff.sh --agent NAME init`.
8. Run `sh /workspace/.agents/skills/aide-manage-agent/scripts/lint-agents.sh NAME`, then `sh /workspace/.agents/skills/aide-manage-common/scripts/lint-all.sh`. Fix every FAIL. Fix each WARN on the new files.
9. Test the agent. Put 2 or 3 test prompts in a scratch file. Say which tests were not run.
10. For a new rule, use `requirements.sh add`, then `requirements.sh check`.
11. Return as `aide-manage-common` says.

## Rules

- Read and write rules only with `requirements.sh`. Reason: the script owns the rules file.
- Do not write a stub file by hand. Reason: the script and templates give the same result each time.
- Do not change an agent that the user did not name. Reason: the user must be able to trust each change.
- For a change to an existing agent, lint before and after. Reason: it shows that the change added no FAIL.
