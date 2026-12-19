---
name: aide-core-skill-lint
description: "Use whenever you lint, check or verify an AIDE skill, agent, script or instruction file, or ask which requirements have no check. Runs scripts/lint.sh, which reports pass or fail by requirement id. Also use it to add a check or a new file kind."
metadata:
  source: local
---

# Core skill lint

`lint.sh` is one frame for all AIDE files. It takes the rules from `requirements.sh` and runs the checks that the check column names.
Below, `LINT` is `sh .agents/skills/aide-core-skill-lint/scripts/lint.sh`.

The old linters still run in `lint-all.sh`, the commit gate and the build workflow. This skill does not replace them yet.

## Steps

1. Run `LINT` for the whole workspace, or `LINT FILE` for one file or folder. A folder includes each file in it that a kind matches. A `NOCHECK` line means that nothing was checked, so do not report a pass.
2. Fix each FAIL line. The id gives the rule: `requirements.sh show ID`.
3. Read the `REVIEW` line. Check by hand those rules that concern your change.
4. After a change to a check or to the check column, run `LINT --drift`.

## Add a check

1. If no rule exists for the check, create it: `requirements.sh add --text T --reason R --applies-to A`. It prints the new id.
2. Write `checks/KIND/NAME.sh`. It gets `FILE` and `ROOT` and exits 0 (pass), 1 (fail) or 3 (not applicable).
3. Give it a `# rules: ID` line.
4. Run `requirements.sh setcheck ID KIND/NAME`. A ready tool is named the same way, for example `script/shellcheck`.

## Add a file kind

Make the folder `checks/KIND/` with a `kind.conf`: lines `match GLOB`, `skip GLOB`, `find GLOB` and `target NAME`. `lint.sh` needs no change.

## Rules

- Keep the rule text in the requirements file only. Reason: a copy in a check would drift.
- Give each check script its rule ids. Reason: `--drift` compares them with the check column.
- Do not remove an old linter until both give the same results. Reason: a removal without proof could lose a check.

## Checks and tests

The check scripts are in checks/ (lint-checks). Run `sh scripts/test-checks.sh` after a change to a check. Rules with no script are listed in checks/JUDGE.md.

## D88 checks

- `document/exception`, `document/value-once` and `document/history` print review lines. They never fail.
- `agent/rule-scope` fails a Rules bullet that names a skill or a script.
- `agent/size` fails an agent file over 40 lines.
- Judgement-only: R238 is in checks/JUDGE.md.
- Files: `checks/document/exception.sh`, `checks/document/value-once.sh`, `checks/document/history.sh`, `checks/agent/rule-scope.sh`, `checks/agent/size.sh`.
