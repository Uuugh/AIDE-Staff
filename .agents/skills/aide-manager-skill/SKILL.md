---
name: aide-manager-skill
description: "Use always when you create, build, change or fix an AIDE skill, agent or template, and when the user says build a skill, new agent, or continue a build. Runs the manager workflow with scripts/workflow.sh, which gives one step at a time and refuses to skip one."
metadata:
  source: local
---

# Manager skill

The script holds the steps and their state for each topic. Models forget steps; the script does not.
Below, `WF` is `sh .agents/skills/aide-manager-skill/scripts/workflow.sh`.

## Steps

1. Run `WF status`. Continue an open topic, or run `WF new TOPIC` (add `--verb change` or `--verb fix` when it is not a new build). Use the topic id that it prints. `new` makes the task folder itself, and keeps a folder that the librarian made for the topic.
2. Run `WF next TOPIC`. Do only the step that it prints.
3. Run the `done` command that it prints. If it refuses, fix the cause.
4. Repeat from step 2 until all steps are done. Then run `WF summary TOPIC` for the return.

The script also does repeated work for you:

- `WF files TOPIC` writes the changed files of the repo to the evidence of the build step.
- `WF run TOPIC -- COMMAND` runs a command in a new scratch folder and records its output and exit code.
- `WF summary TOPIC` prints the files, requirement ids, lint result and skips in 12 lines or fewer.

## Rules

- Take the step text from `WF next`, not from memory. Reason: the script is the one source.
- Pass `--approved` only after the user said yes to what you showed. Reason: the script records approval and cannot check it.
- Do not run `librarian.sh new` for a topic. Reason: `WF new` makes the task folder, and a second call makes a second folder.
- Do not write the store (staff.db) by hand. Reason: it would hide a skipped step.

At the build step, load `aide-manager-skill-build`.
