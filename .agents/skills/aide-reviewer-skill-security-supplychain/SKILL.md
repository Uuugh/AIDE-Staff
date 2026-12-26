---
name: aide-reviewer-skill-security-supplychain
description: "Use when the dependencies, lock files, update tools or licences of a project must be checked for known vulnerabilities and weak version control."
license: MIT
metadata:
  source: local
---

# Reviewer skill security supplychain

Reviews the third-party components a project depends on. Adapted from the MIT project shyamagu-ms/ai-scrum (see `THIRD-PARTY-LICENSES.md`). It reports findings only and edits nothing.

## Steps

1. Find the package files, lock files, Dockerfile package installs and tool downloads in scripts.
2. Check known vulnerabilities. If installed: `trivy fs . --scanners vuln`, `pip audit`, `npm audit` or `osv-scanner`. Otherwise read the files and say the scanner was not run.
3. Check that lock files exist and are committed, and that versions are pinned.
4. Check for broad ranges (`^`, `~`, `>=`) and for `latest` tags in images.
5. Check for automatic updates: `.github/dependabot.yml`, Renovate, or a policy for security updates.
6. Check licences of the dependencies against the project licence, and look for mixed copyleft such as GPL.
7. Check whether a software bill of materials exists. If installed: `trivy fs . --format cyclonedx` to propose one.
8. Return the dependency findings, each with file, line, severity and the name of the check.

## Rules

- Audit rules that apply to every child, such as the scanner wording, are kept by the parent `aide-reviewer-skill-security`. Reason: a second copy would diverge.
