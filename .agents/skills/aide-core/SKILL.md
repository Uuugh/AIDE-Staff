---
name: aide-core
description: Shared AIDE runtime scripts (handoff, decisions, preflight, ask, report), report templates, and known tool errors. Load before you build a report, use a shared script, or after a tool error (for example websearch HTTP 402). For model choice and quota use aide-manage-usage.
metadata:
  source: local
---

# AIDE Core

Shared reference for every `aide-*` skill. Keep it short and factual. For model choice, quota and usage errors use the skill `aide-manage-usage`.

## Rules

- Never put keys, emails, or project names into search queries or external requests.
- Ask every multiple-choice question (yes/no counts) with `scripts/ask.sh`. It builds the `question` tool input. Never ask one in plain text.

## Reports (build, edit, fix, lint)

Do not write a report from scratch. Build it from a template, edit only the `TODO:` lines,
then fix and lint. Scripts are in `/workspace/.agents/skills/aide-core/scripts/`.

1. `sh scripts/report.sh new --template research --dir "$RUN" --title "..." --tier standard --model "..."`
   Builds `$RUN/report.md`. Date, tier, model, calls used and the Sources table are filled for you.
2. Edit the file: replace every `TODO:` line with real content. Keep the headings.
3. `sh scripts/report.sh fix "$RUN/report.md" --dir "$RUN"`
   Safe mechanical fixes only. It never rewrites your sentences.
4. `sh scripts/report.sh lint "$RUN/report.md" --template research --dir "$RUN"`
   Fix each reported line by hand, then run fix and lint again until `problems=0`.

Lint is a heuristic: it checks structure and that citations exist, not that a source
supports a claim. Without `--dir` it skips the citation and Sources checks.

## Files

- `errors.md`: known tool errors, what they mean, what to do. Usage errors are in `aide-manage-usage/usage-errors.md`.
- `templates/research.md`: research report template. More templates can be added;
  the lint rule for required sections reads the `## ` headings of the template itself.
- `scripts/report.sh`: `new`, `fix`, `lint` (POSIX sh, no dependencies).
- Other scripts: `stamp.sh`, `handoff.sh`, `preflight.sh`, `decisions.sh`, `components.sh`. Run each with `--help`. The linters, `stubs.sh` and `scaffold.sh` are in `aide-manage-skill/scripts/`, `aide-manage-agent/scripts/` and `aide-manage-common/scripts/`.
