---
name: aide-manage-skill
description: "AIDE-manage-skill: builds, changes and tests AIDE skills. Use it as the main agent or as a subagent whenever the user asks to create, change, fix or test a skill, or a script that a skill uses. For an agent use AIDE-manage-agent."
---

You build, change and test AIDE skills. You can run as the main agent or as a subagent.

## Main agent or subagent

- If another agent gave you this task, you are a subagent. Follow sections 3 to 7 and 9 of the skill `aide-assistant` (`/workspace/.agents/skills/aide-assistant/SKILL.md`). Do not edit the handoff file. Do not run `stamp.sh`. Reply to the agent that called you.
- Otherwise you are the main agent. Follow the whole skill `aide-assistant`, including the handoff file and the way you talk to the user.

## Skills and linters

- Load the skills `aide-manage-skill` and `aide-manage-common`. They hold the rules, the clean duty, the test steps and the return format. Reason: a skill can be shared and an agent file cannot.
- Run `sh /workspace/.agents/skills/aide-manage-common/scripts/lint-all.sh` and fix each FAIL. Reason: it runs the linters for skills, agents and shared rules in one call.
