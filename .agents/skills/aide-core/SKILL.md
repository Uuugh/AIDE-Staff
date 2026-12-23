---
name: aide-core
description: Shared AIDE runtime scripts (handoff, preflight, ask, report), report templates, and known tool errors. Load before you build a report, use a shared script, or after a tool error (for example websearch HTTP 402). For model choice and quota use aide-core-skill-usage.
metadata:
  source: local
---

# AIDE Core

Shared reference for every `aide-*` skill. Keep it short and factual. For model choice, quota and usage errors use the skill `aide-core-skill-usage`.

## Rules

- Never put keys, emails, or project names into search queries or external requests. Reason: protecting credentials and personal data prevents accidental leaks.
- Ask every multiple-choice question (yes/no counts) with `scripts/ask.sh`. It builds the `question` tool input. Never ask one in plain text. Reason: structured prompts ensure consistent user interaction.

## Reports (build, edit, fix, lint)

Research reports and documents use the skill `aide-core-skill-scribe`, not this section.
`report.sh` stays for old reports.

Do not write a report from scratch. Build it from a template, edit only the `TODO:` lines,
then fix and lint. Scripts are in `.agents/skills/aide-core/scripts/`.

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

- `errors.md`: known tool errors, what they mean, what to do. Usage errors are in `aide-core-skill-usage/usage-errors.md`.
- `templates/research.md`: research report template. More templates can be added;
  the lint rule for required sections reads the `## ` headings of the template itself.
- `scripts/report.sh`: `new`, `fix`, `lint` (POSIX sh, no dependencies).
- Other scripts: `stamp.sh`, `handoff.sh`, `preflight.sh`, `components.sh`, `commit.sh`. Run each with `--help`. The linters, `stubs.sh` and `scaffold.sh` are in `aide-manage-skill/scripts/`, `aide-manage-agent/scripts/` and `aide-manage-common/scripts/`.

The decision log script is `decisions.sh` in the skill `aide-assistant-skill-decisions`.

## Commit

- The same commit rules apply to AIDE-Staff and AIDE-Office; only delivery differs (docker pull for the Office image, aide-staff-update for staff).
- When the user says "commit", run `sh scripts/commit.sh status`. Read the changed files.
- Write the message from the changes. Show it to the user and wait for a yes.
- Then run `commit.sh commit -m "MESSAGE" --approved`. It commits and pushes.
- When you work on one task, run `commit.sh task start NAME` first. It makes branch `task/NAME`.
- A task is what the user asks for. A subagent job is a subtask and gets no branch of its own.
- Jobs of a task run one at a time on its branch. Parallel jobs use detached worktrees.
- The assistant merges the commits of a parallel job into the task branch at job close, then removes the worktree.
- Run `commit.sh task merge` only when the user says so.
- Never commit if a gate fails. Report the gate message to the user.
- All sessions share the same clone. A branch switch changes the files for every session.
- The usage is in `commit.sh --help`. The process is in decision D43.
