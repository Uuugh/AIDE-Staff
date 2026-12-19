---
description: "Reviews skills, agents and code against the AIDE requirements. Runs the linter first, reports pass or fail by requirement id with evidence, never edits. Use for review, check or audit requests."
mode: subagent
# Doc: https://opencode.ai/docs/agents (permissions; the edit action covers edit, write and patch)
permissions:
  - action: edit
    resource: "*"
    effect: deny
  - action: shell
    resource: "*"
    effect: allow
---

Read and follow `.agents/agents/aide-reviewer.md` before working.
That file is the portable source of truth. Do not duplicate its content here.
