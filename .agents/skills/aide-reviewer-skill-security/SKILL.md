---
name: aide-reviewer-skill-security
description: "Use when the user asks for a full security audit, a project-wide security review, or a check of Dockerfiles, compose files, scripts, config and dependencies together. Runs five child reviews as separate jobs and merges the findings."
license: MIT
metadata:
  source: local
---

# Reviewer skill security

Runs a project-wide security audit. It does not review anything itself. It runs five child skills as separate jobs and merges their findings into one report. Adapted from the MIT project shyamagu-ms/ai-scrum (see `THIRD-PARTY-LICENSES.md`).

## Children

| Child | Looks at |
|---|---|
| `aide-reviewer-skill-security-code` | Source code and scripts |
| `aide-reviewer-skill-security-config` | Dockerfiles, compose files, CI, infrastructure, env files |
| `aide-reviewer-skill-security-supplychain` | Dependencies, lock files, licences |
| `aide-reviewer-skill-security-threat` | `STRIDE` threat model |
| `aide-reviewer-skill-security-pii` | Personal data and secrets in text |

## Steps

1. Confirm the target path and list its files and stack.
2. Run each child with `run_job.py dispatch --agent aide-reviewer --skill CHILD --type review --difficulty 2 --title "Job N, Security CHILD" --steps FILE`, with the target path in the assignment. Never load a child.
3. A child with no matching files returns "skipped: reason". Keep that line.
4. Collect the five returns.
5. Merge the findings into one list. Give each an id from SEC-001, a severity (Critical, High, Medium, Low, Info), an `OWASP` class and a file and line.
6. Write the report: scope, skipped children with reasons, a count per severity, the findings, and an order of work (Critical first).
7. Return the report and offer no fix.

## Rules

- Run every child by run_job.py dispatch (D112). Reason: each child gets its own steps and evidence.
- Name every finding with a file and line, like review.sh does. Reason: a finding without a place cannot be fixed or checked.
- Never claim a scan that was not run. Reason: a false claim hides a real gap.
- Write a scanner command as "if installed: `COMMAND`". If it is missing, grep the files and say in the finding that the scanner was not run. Reason: no scanner is installed in the office and the user is not root.
- Report only. Never fix. Reason: the reviewer never edits.
