---
name: aide-reviewer-skill-security-pii
description: "Use before a prompt goes to a free model, when checking text for personal data or secrets, and when redacting them. Runs scripts/pii-check.sh, pii-secrets.py and pii-names.py."
metadata:
  source: local
---

# Core skill pii

AIDE checks prompts for secrets and personal data before they reach a free model. The scripts redact matches and report only detector names and positions. A finding blocks dispatch unless the task uses a paid model.

## Steps

1. Run `sh .agents/skills/aide-reviewer-skill-security-pii/scripts/pii-check.sh FILE` on a file of the prompt text.
2. If the exit status is 10, refuse the free model and pass `--private yes` to `dispatch`.
3. Use `scripts/pii-secrets.py` for layer 1 patterns and `scripts/pii-names.py` for layer 2 names.
4. Read `references/detectors.md` for the pattern list, exit codes and limits.

## For the assistant

- `dispatch` calls `pii-check.sh` when the chosen model is free (`usage.is_free`).
- A finding returns "personal data or a secret in the prompt: use --private yes" and stores no task.
- A warning about Presidio means names and locations were not checked.
- Never paste a prompt with secrets into a free provider after a failed check. Reason: free providers may keep the text.

## Rules

- Keep the filters local with no network calls. Reason: prompts can hold secrets and personal data.
- Report each finding as a detector name and character offsets only. Reason: a log must not leak what it found.
- Replace each match with `REDACTED` and leave clean bytes unchanged. Reason: redacted output stays safe to display or store.
- Treat exit 10 as a finding, 0 as clean, 2 as a usage error and 3 as a missing engine. Reason: callers need one status map.
- Do not install Presidio, spaCy or detect-secrets from these scripts. Reason: the environment owns installed packages.
