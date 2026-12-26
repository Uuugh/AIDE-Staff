---
name: aide-reviewer-skill-security-threat
description: "Use when a system needs a STRIDE threat model: a data flow with trust boundaries, threats per element and a scored risk list."
license: MIT
metadata:
  source: local
---

# Reviewer skill security threat

Builds a `STRIDE` threat model of a system from its files. Adapted from the MIT project shyamagu-ms/ai-scrum (see `THIRD-PARTY-LICENSES.md`). It reports findings only and edits nothing.

## STRIDE

| Category | Meaning | Usual mitigation |
|---|---|---|
| Spoofing | Pretending to be a user or system | Strong authentication |
| Tampering | Changing data or code without permission | Integrity checks, signatures |
| Repudiation | Denying an action | Audit logs, timestamps |
| Information disclosure | Reaching data without permission | Encryption, access control |
| Denial of service | Making the service unavailable | Rate limits, scaling |
| Elevation of privilege | Gaining rights that were not given | Least privilege, input checks |

## Steps

1. Name the system and the files that describe it, such as compose files, scripts and config.
2. Write the data flow: outside actors, processes, data stores and flows with their protocols. Mark each trust boundary.
3. Apply all six `STRIDE` categories to every element. Record the threat, its impact, the mitigation that exists and the risk that remains.
4. Score each threat: impact (1 to 5) times likelihood (1 to 5). Rank the list.
5. Return the ranked threats. For each, give the file and line that shows it, or say which file is missing.

## Rules

- Say "not shown in the files" for a threat that no file confirms. Reason: a guess must not look like a finding.
- The parent `aide-reviewer-skill-security` holds the rules all five children share. Reason: threat work then repeats no wording.
