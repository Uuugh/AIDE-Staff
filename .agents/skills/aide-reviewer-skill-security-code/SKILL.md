---
name: aide-reviewer-skill-security-code
description: "Use when source code or scripts must be checked for leaked secrets, injection, weak crypto, broken authentication, unsafe error handling or API exposure, by OWASP Top 10:2025."
license: MIT
metadata:
  source: local
---

# Reviewer skill security code

Reviews source code and scripts against `OWASP` Top 10:2025. Adapted from the MIT project shyamagu-ms/ai-scrum (see `THIRD-PARTY-LICENSES.md`). It reports findings only and edits nothing.

## Steps

1. Scope the files: source, scripts, config files, package files and `.gitignore`.
2. Check secrets. If installed: `gitleaks detect --source . --report-format json --report-path SCRATCH/gitleaks.json`. Otherwise run the greps in Checks and say the scanner was not run.
3. Check `.gitignore` for `.env`, `*.key`, `*.pem`, `*.pfx`, `secrets/` and `credentials/`.
4. Check dependencies for known vulnerabilities. If installed: `pip audit`, `npm audit` or `osv-scanner`. Otherwise read the lock files and say the scanner was not run.
5. Check authentication: password hashing with bcrypt, scrypt or Argon2, JWT algorithm not `none`, new session id after login, brute-force limits, `PKCE` and state for OAuth.
6. Check input handling: SQL injection, XSS (`innerHTML`, `dangerouslySetInnerHTML`), command injection (`exec`, `eval`, `subprocess`, `os.system`, unquoted shell variables), `SSRF` and path traversal.
7. Check crypto: no MD5, SHA-1, DES or RC4 for security use, AES-256 or stronger, TLS 1.2 or higher, no hard-coded keys.
8. Check errors and logs: no stack traces to the user, no personal data or secrets in logs, login success and failure logged.
9. Check API security: authentication on every endpoint, no `CORS` `*`, rate limits, `CSRF` protection, no excess data, security headers (CSP, X-Frame-Options, `HSTS`, X-Content-Type-Options).
10. Return each finding with file and line, severity and `OWASP` class.

## Checks

```sh
grep -rnE "password\s*=|api[_-]?key\s*=|secret\s*=|token\s*=|connection[_-]?string\s*=" --include="*.sh" --include="*.py" --include="*.js" --include="*.ts" .
```

## Rules

- Write scanner output only to a scratch folder, never into the repo. Reason: reports must not become deliverables by accident.
- The shared audit rules live in the parent skill `aide-reviewer-skill-security`, for example how a finding names its place. Reason: one written copy cannot drift.
