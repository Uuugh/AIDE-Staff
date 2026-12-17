---
name: aide-assistant-skill-decisions
description: "Use whenever the user decides something, when you record, look up, list or replace a decision, or when a rule needs its decision id (D12). Reads and writes the private decision log with scripts/decisions.sh."
metadata:
  source: local
---

# AIDE decision log

One log holds every decision, so the next session and other agents can repeat the work. Run `sh /workspace/.agents/skills/aide-assistant-skill-decisions/scripts/decisions.sh COMMAND`. `--help` lists the commands.

## Workflow

1. Run `find TERM` to look for an earlier decision on the subject.
2. Write one entry with its full context: the steps in order, the commands, the paths, what was tested and what not to do. Never enter a summary.
3. Run `add --title T --decision D --why W`. To replace a decision, add `--supersedes D3`.
4. Run `show ID` and check the entry. Tell the user its id.

## Rules

- Change the log only with the script. Reason: it keeps the columns, the ids and the history.
- The log is `/workspace/.agents/agents/decisions.tsv`. Do not copy it into a skill folder and do not commit it. Reason: it holds names and email addresses.
- Set `AIDE_DECISIONS_FILE` to use another file, for example in a test. Reason: a test must not write to the real log, and every script that reads it uses this one setting.
- One writer at a time. Reason: the script takes no lock.
