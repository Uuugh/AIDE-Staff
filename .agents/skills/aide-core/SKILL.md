---
name: aide-core
description: Shared AIDE rules for picking a model within quota limits and handling known provider/tool errors. Load before launching subagents, running expensive research, or after a model/tool error (quota exceeded, model_not_found, HTTP 402).
metadata:
  source: local
---

# AIDE Core

Shared reference for every `aide-*` skill. Keep it short and factual.

## Pick a model

1. Read `ladder.md` (editable; the user owns it).
2. Optionally call `quota_status` inside `execute` for a rough view of remaining quota.
   It is a hint, not a guarantee: a provider can show `ok` and still fail at run time.
3. Take the first ladder entry that is not marked unusable. Launch the work on it.
4. If the run fails, look the error up in `errors.md`, mark the entry in `ladder.md`
   (with the date and the error), and move to the next entry.
5. Look model IDs up with the `models` tool. Never guess an ID.
6. Use the `low` effort variant by default. Go higher only when the task needs it.
7. Tell the user, in one line, which model was used and why.

## Check usage

`quota_status` reports percent LEFT. Caution at 70% used (30% left): tell the user in one line and prefer cheaper models. Warning at 85% used (15% left): ask before you start new large work.
A reading older than 10 minutes is stale: read it again. If percent left goes UP, the window reset.
The status can be wrong (it said `ok` for an exhausted Copilot allowance). A failed run beats a good reading.

## Rules

- A successful run is the only real test that a model works.
- Do not retry the same failing model repeatedly. Move down the ladder.
- Ask the user before using a paid model that the ladder does not already allow.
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

- `ladder.md`: ordered model fallback list and its status notes.
- `errors.md`: known errors, what they mean, what to do.
- `templates/research.md`: research report template. More templates can be added;
  the lint rule for required sections reads the `## ` headings of the template itself.
- `scripts/report.sh`: `new`, `fix`, `lint` (POSIX sh, no dependencies).
- Other scripts: `stamp.sh`, `handoff.sh`, `preflight.sh`, `decisions.sh`, `components.sh`. Run each with `--help`. The linters, `stubs.sh` and `scaffold.sh` are in `aide-manage-skill/scripts/`, `aide-manage-agent/scripts/` and `aide-manage-common/scripts/`.
