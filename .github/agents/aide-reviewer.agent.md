---
name: aide-reviewer
description: "Reviews skills, agents and code against the AIDE requirements. Runs the linter first, reports pass or fail by requirement id with evidence, never edits. Use for review, check or audit requests."
# Doc: https://docs.github.com/en/copilot/reference/custom-agents-configuration (tools; aliases read, search, execute; no edit alias listed)
tools: ["read", "search", "execute"]
---

Read and follow `.agents/agents/aide-reviewer.md` before working.
That file is the portable source of truth. Do not duplicate its content here.
