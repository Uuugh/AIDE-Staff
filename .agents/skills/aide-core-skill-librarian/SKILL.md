---
name: aide-core-skill-librarian
description: "Use whenever an agent starts a task that produces a deliverable, saves research, notes, test output or a result, or looks for earlier work. Files it with scripts/librarian.sh, one folder per task; helpers write into the owner's folder."
metadata:
  source: local
---

# Core skill librarian

The script files each task as `ROOT/AGENT/DATE-VERB-SUBJECT.d/` with its page beside it, and keeps the record itself. So the user and other agents find each result.
Below, `LIB` is `sh /workspace/.agents/skills/aide-core-skill-librarian/scripts/librarian.sh`. `LIB --help` lists the commands and the verbs.

## Steps

1. Run `LIB find WORD` to look for earlier work.
2. Run `LIB new AGENT VERB SUBJECT`. The task id is the folder name without `.d`. Give it to each helper.
3. Put research in `research/`, comparisons in `compare/`, throwaway files in `tmp/`.
4. Write a deliverable with `LIB write TASK NAME` or `append` (text on stdin), or `edit TASK NAME --old S --new S`; then lint prints only the failing lines. Run a test as `LIB run TASK -- CMD...`, and record a finding with `LIB note TASK TEXT`.
5. For a page, run `scribe.sh new TASK --as KIND` and `scribe.sh format TASK` (skill `aide-core-skill-scribe`).
6. Run `LIB close TASK --result TEXT`. Then run `LIB index`.

## Rules

- A helper uses the owner's task id and makes no task of its own. Reason: the work of one task stays in one place.
- Do not edit `memory.md`, `workflow.tsv` or a log. Reason: they are the record of what happened.
- Keep nothing you need in `tmp/`. Reason: `close` removes it.
- Do not put secrets in notes or commands. Reason: the files are read and published; the script refuses only the obvious ones.
