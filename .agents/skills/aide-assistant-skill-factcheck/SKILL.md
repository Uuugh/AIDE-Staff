---
name: aide-assistant-skill-factcheck
description: Use this skill whenever an assistant drafts a reply, to check it against facts, sources, verified claims, and required reply formats before the user sees the response. Triggers on draft verification, pre-display check, fact-checking assistant replies, and ensuring verified/unverified statuses are correct.
metadata:
  source: local
---

# Factcheck Assistant Replies

This skill provides a pre-display check script (`scripts/factcheck.py`) that reviews an assistant's draft reply before the user sees it, catching unverified facts, unsupported claims, unfulfilled promises, and format violations.

## Workflow

1. Draft the reply internally.
2. Run the fact checker script on the draft and source files/commands.
3. Fix any reported problems or mark unverified rows explicitly.
4. Display the reply only when the check passes or issues are resolved.
