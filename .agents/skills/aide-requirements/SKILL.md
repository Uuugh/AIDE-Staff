---
name: aide-requirements
description: "Use for any question about AIDE requirements, the rules that all agents and skills must follow. Load it before you list, add, retire or check a requirement, and whenever a rule needs its reason or its decision id. Always run scripts/requirements.sh instead of reading the TSV."
metadata:
  source: local
---

# Requirements

This skill keeps the rules for AIDE agents and skills in one file, `requirements.tsv`. Each rule has a reason and a target. A script reads and writes the file, so the format stays the same.

## Steps

1. Run `sh .agents/skills/aide-requirements/scripts/requirements.sh --help` to see the commands.
2. List the rules for your target with `requirements.sh list --for X`. X is `skill`, `agent`, a script name or a file name.
3. Add a rule with `requirements.sh add --text T --reason R --applies-to A`. Name its check with `requirements.sh setcheck ID KIND/NAME`. Retire one with `requirements.sh retire ID --decision Dn`.
4. Run `requirements.sh check` after each change. Fix each message it prints.
5. Run `scripts/test-requirements.sh` after a change to the check. It covers an orphan reference, a duplicate id and a malformed row.

## Rules

- Never read or edit `requirements.tsv` by hand. Reason: only the script keeps the columns and the ids correct.
- Never delete a rule. Retire it with a decision id. Reason: the history shows why a rule went away.
- Give each rule a reason when you add it. Reason: a reader who knows the reason can apply the rule in a new case.
