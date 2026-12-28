---
name: aide-coder-skill-python
description: "Write or review a Python tool for this office: plain standard library, python3 -I, argparse with --help, one purpose per function, a plain comment on every function, class and block, exit codes 0, 1 and 2, and tests beside the script. Use when a user asks to create, change, debug or review a Python script or tool, including run_job.py, usage.py or staffdb.py."
metadata:
  source: local
---

# Python tool writing and review

This skill sets how a Python tool of this office is written and checked. The owner
does not read code, so the comments and the exit codes are how the owner follows it.
Load it for each `.py` script you write or change (see the build workflow, step 1420).
Shell scripts use `aide-coder-skill-bash`.

## Steps

1. Decide that Python is the right tool: structured data, JSON, SQLite or more than a
   few stages of logic. Plain pipes and file tests stay in shell.
2. Start the file with `#!/usr/bin/env python3` and a one-line comment that says what
   the tool does. Use only the standard library; add no package to install.
3. Build the interface with `argparse`: give `prog`, a `description`, one help text
   per option, and a `main(argv=None) -> int` that returns the exit code.
4. Write each function with one purpose. Put a `#` comment line above every `def` and
   `class`, and above each block of lines with one purpose inside a function (R256).
5. Check each changed script: `python3 -I -m py_compile FILE`, then run its tests, then
   run `lint.sh FILE` for the `tool-comments` check. Test bad input and each exit code.
6. Run `sh .agents/skills/aide-core/scripts/preflight.sh --require python3` before you
   write or change a script.

## Rules

- Run the tool as `python3 -I FILE`. Reason: `-I` ignores the environment and the current folder on the import path, so a stray `json.py` cannot replace a module.
- Use only the standard library, and import at the top of the file. Reason: the office installs no packages, so each tool must run on the image as it is.
- Parse options with `argparse`, and make `--help` work. Reason: the user and the other assistants read `--help` to learn how to call a tool.
- Exit 0 on success, 1 on a runtime problem and 2 on a usage error; argparse exits 2 by itself. Reason: the callers test these codes, and the code tells them what kind of failure happened.
- Print one short line to stderr for each problem, and say what to do next. Reason: a message that names the fix saves a round trip with the owner.
- Keep stdout for the data the caller reads and stderr for messages. Reason: a caller that pipes stdout must not get a warning mixed in.
- Give each function, class and block a comment in plain words that says what it does and why (R256). Reason: the owner does not read code (D130).
- Do not edit `staff.db` by hand, and do not write SQL into it from a new tool. Change jobs only through `staffdb.py`, or `run_job.py` for a job step. Reason: those scripts allow only valid changes.
- Never use `eval`, `exec`, `pickle` on data from outside, or `shell=True`; pass a list to `subprocess.run`. Reason: a value from a file or a user must not run as code.
- Put each side effect behind a `--dry-run` flag that changes nothing. Reason: a caller can read what would happen before it happens.
- Do not hardcode a workspace path; take it from the script's location or from the variables that `paths.sh` sets (R231). Reason: the office can move.
- Put each temporary folder under `tempfile.mkdtemp` and remove it in a `finally` block. Reason: a crash must not leave files behind.
- Write the tests as `test-NAME.py` beside the script, with the standard `unittest`, and find the files from `Path(__file__).resolve().parent`. Reason: the tests then run from any folder, and the paths do not depend on the caller.
- Keep each file to one purpose; split a long tool into functions in one file, or into two files that each do one thing. Reason: a reader can then check each function.
