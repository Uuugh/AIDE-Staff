---
name: aide-coder-skill-dart-quality
description: Format, analyze, and verify Dart code with deterministic Bash checks
metadata:
  source: local
---

Use this skill when implementing or reviewing Dart code.

## Workflow

1. Inspect the package and its existing analysis configuration.
2. Make the smallest change that satisfies the acceptance criteria.
3. Run `scripts/check.sh` from the package root.
4. Fix formatting and analyzer findings rather than suppressing them without justification.
5. Report the exact command and result.

The helper script requires `pubspec.yaml`; it exits successfully with an explanatory message when run outside a Dart package.
