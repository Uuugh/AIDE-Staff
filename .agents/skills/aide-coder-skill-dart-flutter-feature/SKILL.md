---
name: aide-coder-skill-dart-flutter-feature
description: Implement Flutter features with focused widget tests and repeatable verification
metadata:
  source: local
---

Use this skill for Flutter UI, state, navigation, and feature work.

## Workflow

1. Read the repository architecture and locate the nearest analogous feature.
2. Confirm the story's acceptance criteria and identify the smallest vertical slice.
3. Implement UI, state, and data changes using existing project conventions.
4. Add focused unit or widget tests for observable behavior.
5. Run `scripts/test.sh` with a targeted test path, then run broader checks when practical.
6. Check accessibility, loading, empty, error, and responsive states when relevant.

The helper accepts the same arguments as `flutter test`, for example `scripts/test.sh test/features/login`.

## Code rules

Moved word for word from `AGENTS.md` on 2026-12-14.

- Use null-safe Dart and prefer final fields and immutable models where practical. Reason: type safety prevents runtime errors and immutable state simplifies reasoning.
- Separate domain logic, state management, and UI according to the existing architecture. Reason: clear separation of concerns keeps the codebase maintainable.
- Keep widgets small and rebuild cost conscious. Reason: small widgets improve rendering performance and testability.
- Do not commit generated platform artifacts or secrets unless the repository already expects them. Reason: generated files bloat the repository and secrets must not be leaked.
