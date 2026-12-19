---
name: aide-reviewer
description: "Reviews skills, agents and code against the AIDE requirements. Runs the linter first, reports pass or fail by requirement id with evidence, never edits. Use for review, check or audit requests."
# Doc: https://code.claude.com/docs/en/sub-agents (tools, disallowedTools). Bash stays allowed for the linter; disallowedTools removes Edit/Write even when inherited.
tools: Read, Grep, Glob, Bash
disallowedTools: Edit, Write, NotebookEdit
---

Read and follow `.agents/agents/aide-reviewer.md` before working.
That file is the portable source of truth. Do not duplicate its content here.
