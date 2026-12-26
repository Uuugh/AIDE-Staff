---
name: aide-reviewer-skill-security-config
description: "Use when Dockerfiles, compose files, CI workflows, IaC or environment files must be checked for unsafe configuration, such as a Docker socket mount, root user or published ports."
license: MIT
metadata:
  source: local
---

# Reviewer skill security config

Reviews Dockerfiles, compose files, CI workflows, infrastructure files and environment files for unsafe settings. Adapted from the MIT project shyamagu-ms/ai-scrum (see `THIRD-PARTY-LICENSES.md`). It reports findings only and edits nothing.

## Steps

1. Find the files: `Dockerfile*`, `docker-compose*.yml`, `compose*.yml`, `.github/workflows/*.yml`, `*.tf`, `.env*`, and shell scripts that start containers.
2. Check each Dockerfile: official minimal base image, a non-root `USER`, no needless packages, multi-stage build, no secrets in `ARG` or `ENV`.
3. Check each compose file against the list in Docker and compose checks.
4. Check each CI workflow. Secrets come from the secret store. Third-party actions are pinned to a commit or tag. Scanning is part of the pipeline.
5. Check infrastructure files: no public access, encryption on, narrow network rules. If installed: `trivy config .` or `checkov -d .`. Otherwise read the files and say so.
6. Check environment files: `.env.example` holds no real values, debug is off, log level is not `DEBUG` in production.
7. If installed: `trivy fs . --severity CRITICAL,HIGH`. Otherwise say the scanner was not run.
8. Return each finding with file and line, severity and the check name.

## Docker and compose checks

Check every one of these by name. Report each hit as a finding.

- Docker socket mounted into a container (`/var/run/docker.sock`).
- Container user root or `0:0`, or no `USER` line.
- `privileged: true`, `cap_add`, and `security_opt` with `seccomp` or `apparmor` set to `unconfined`.
- `network_mode: host`.
- Ports published on `0.0.0.0`, or published without a `127.0.0.1:` prefix.
- A read-write mount of a database or key folder.
- Ssh keys or login files copied or mounted (`.ssh`, `id_rsa`, `authorized_keys`, `auth.json`).
- A package installed from a script piped from the web (`curl ... | sh`, `wget ... | bash`).
- Secrets in `environment:` or `ARG`.

## Rules

- For config findings, the parent skill `aide-reviewer-skill-security` sets the shared rules of this audit. Reason: they are written once, and each hit above is a finding.
