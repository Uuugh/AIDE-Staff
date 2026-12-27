---
name: aide-core-skill-localsearch
description: "Use always as the inward pass of research, before any external search: find what this office already has in decisions, the to-do list, jobs, deliverables and code on every branch. Use it before you answer from the current checkout alone, because finished work can sit on an unmerged branch. Runs scripts/inward.sh and names the branch of each hit."
metadata:
  source: local
---

# Researcher skill inward

Research must not answer from the current checkout alone. Finished work often exists on a branch that is not merged yet, in a decision, or in a filed task. This skill finds it first. Its script is read-only: it never writes to a repo, to `staff.db` or to the deliverables.

## Steps

The steps are in `workflow.txt` of this skill. `INWARD` is `sh .agents/skills/aide-core-skill-localsearch/scripts/inward.sh`.

1. Run `INWARD TERM...`. All terms must match. It prints one line per hit: `KIND  PLACE  ID  LABEL  STATUS`. Run `INWARD --help` for the sources.
2. Run it again for each other name of the main term, such as a command name and the file name.
3. Read each hit at its source before you cite it. For a hit on a branch, run `git -C REPO show BRANCH:PATH`. For a decision, run `decisions.sh show ID`.
4. Write each hit with its place, id and status into the findings of the research task, with `librarian.sh write`.
5. Say if the findings answer the question, answer part of it, or answer none of it. Give the gap, so that the external search covers only the gap.

## Reading the status

- `on main`: the blob is on the main branch. Other branches may hold it too.
- `exists on BRANCH, unmerged`: only branches that are not main hold this blob. Write it as it is. Do not write "not found".
- `none`: no source has a hit. Say which sources you searched.

## Rules

- Write `exists on BRANCH, unmerged` or `on main` for each hit. Reason: the user found that answers from the current checkout alone miss finished upgrades.
- Never search the `AIDE-Staff-*` worktree folders. Reason: each one repeats a branch that the repo search already covers.
- Treat the office checkout as its own source. Reason: it can be behind or ahead of the project repo, and agents run from it.
- `aide-researcher-skill` calls this skill with `run_job.py dispatch`, and does not load it (D112). Reason: the called work then has its own steps and evidence.
- State the scope when you report no hit: the sources, the branch count and the terms. Reason: "none found" without a scope proves nothing.
- The to-do list is in `staff.db`, where the script reads it, and not in a `todo.md`. Reason: the old `todo.md` files are only in filed tasks, which the deliverable search finds.

## What the script searches

- Decisions: `decisions.sh find --all`, including superseded rows.
- `staff.db`, read only: jobs (title, skill, assignment), to-do items and list items.
- Deliverables: `librarian.sh find` for the first term.
- Files: `git grep` on every branch tip (`refs/heads`, `refs/remotes/origin`) of the AIDE-Staff repo, the AIDE-Office repo and the office checkout. A hit is one line per blob.
- Commits: `git log --all` with `--grep` for the message and `-S` for the terms as one phrase.

Tests: `sh .agents/skills/aide-core-skill-localsearch/scripts/test-inward.sh`.

No linter checks the rules above. They are judged at review.
