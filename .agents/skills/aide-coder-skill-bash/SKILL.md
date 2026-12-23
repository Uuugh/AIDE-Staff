---
name: aide-coder-skill-bash
description: Write or review Bash and POSIX shell scripts safely. Use this skill whenever a user asks to create, scaffold, refactor, debug, or review a shell script, CLI wrapper, installer, deployment, backup, maintenance job, CI shell block, Makefile recipe, or shell pipeline. Decide first whether shell is appropriate, then apply safe parsing, quoting, validation, traps, temporary-file, dry-run, idempotency, portability, and verification practices.
license: MIT
compatibility: Bash 3.2+ or POSIX sh; bash/sh and ShellCheck are required for a clean verification.
metadata:
  source: local
  version: "1.0.0"
---

# Bash/POSIX script writing and review

## 1. Choose the tool and boundary first

Before writing shell, ask whether the task needs structured data, substantial state,
complex arithmetic, JSON/YAML/XML parsing, or more than a small number of pipeline
stages. Prefer a dedicated tool (for example `jq`, `yq`, `rg`, or Python) when it
reduces quoting and portability risk. If shell remains appropriate, choose deliberately:

- Bash: `#!/usr/bin/env bash`, stay within Bash 3.2 if macOS compatibility matters.
- POSIX: `#!/bin/sh`, use only POSIX syntax; no arrays, `[[ ]]`, `local`, or `pipefail`.
- Require Bash 4+ explicitly when using newer features; do not silently assume it.

State which boundary you selected and any non-portable commands (`mktemp`, `flock`,
`readlink`, `sed -i`, GNU flags, etc.).

## 2. Build a safe interface

For Bash, begin with `set -Eeuo pipefail`; for POSIX sh use `set -eu` (there is no
portable `pipefail`). Keep `main "$@"` as the entry point and return from helpers;
reserve `exit` for the top-level flow.

Support `--help`, `--`, short flags, long flags, and both `--key value` and
`--key=value` forms where values are needed. Reject unknown options, missing values,
unexpected positionals, duplicate/conflicting modes, and malformed values with a
concise diagnostic and exit status 2. Do not treat a value beginning with `-` as a
flag when it is the argument to a recognized option. Parse with `case`, shifting only
after consuming an option and its value. Use arrays for Bash argument lists; in POSIX
sh, append safely with `set --`.

Validate all inputs and required commands before side effects:

```bash
[[ -d $src ]] || die "not a directory: $src"
[[ $count =~ ^[0-9]+$ ]] || usage_error "--count must be a non-negative integer"
command -v curl >/dev/null 2>&1 || die "curl is required"
```

Quote every expansion. Use `printf`, `read -r`, `command -v`, `--` before
path operands, and `while IFS= read -r ...`; never parse `ls` or construct a command
by interpolating one string. Keep stdout for data and stderr for diagnostics/logs.
Never put secrets in arguments or debug logs; prefer an environment variable or
protected file and disable tracing around secret handling.

Comment every function and each block of lines with one purpose in plain words, for a reader who does not know shell (R252).

## 3. Make side effects explicit and reversible

Put every mutating external command behind a function such as:

```bash
run() {
  if (( DRY_RUN )); then
    printf '[dry-run]' >&2; printf ' %q' "$@" >&2; printf '\n' >&2
  else
    "$@"
  fi
}
```

Provide `--dry-run` for meaningful side effects and make it truthful: it may inspect
but must not create, delete, upload, install, or alter state. Prefer idempotent
operations (create the desired state, atomic replacement, “already present” success)
and explain what is skipped or already satisfied. Destructive actions must be opt-in:
default to no deletion or overwrite. Require an explicit `--yes` or equivalent for
non-interactive destructive use. Refuse destructive work when stdin is not a
terminal unless that opt-in is present. Never make `rm -rf`, broad privilege changes,
or system-path replacement the default.

Use a private temporary directory created by `mktemp -d` (with a restrictive `umask`)
and remove it with an `EXIT` trap. For files, create the temporary file in the target
directory and `mv` it into place only after successful generation. Check paths before
using cleanup expansions; do not let an empty variable turn cleanup into a broad
`rm -rf`.

## 4. Traps and strict-mode caveats

Use traps for cleanup and signal-aware status preservation. An `ERR` trap is useful for diagnostics, not a substitute for handling errors.
`set -e` is suppressed in conditions, `&&`/`||` lists, some pipeline contexts,
command substitutions, and functions called from conditional tests. Check expected failures explicitly:

```bash
if ! output=$(some_command); then
  die "some_command failed"
fi
```

Do not hide failures with `local value="$(...)"`; declare first, then assign. Be
careful with command substitutions and subshells: variable changes do not propagate
back. Use `pipefail` in Bash when pipeline failure matters, but remember it is not
POSIX. Preserve the original exit status in cleanup and use conventional statuses:
0 success, 1 runtime failure, 2 usage error, 130/143 interruption.

## 5. Review and verify

For new or changed scripts:

1. Read the complete interface and identify every side effect, privilege boundary,
   network fetch, untrusted input, and platform-specific assumption.
2. Run `bash -n script` (or `sh -n script`) and then run `shellcheck script`.
   ShellCheck is a required verification step, not an optional enhancement. If
   it is unavailable in the current environment, report verification as blocked
   and do not claim the script is clean. Install it or use CI before declaring
   the work verified.
3. Exercise `--help`, malformed options, missing values, `--key=value`, `--`,
   paths containing spaces, empty input, and expected command failures.
4. Run the real operation first in a disposable fixture with `--dry-run`; then test
   idempotency by running twice. Assert no real system paths are touched.
5. Review the diff for unquoted expansions, unsafe `eval`, `sudo`/root assumptions,
   download-and-execute behavior, temporary-file races, glob surprises, and
   destructive defaults. Refuse or redesign requests whose default behavior is
   destructive or whose safety cannot be established.

Report the selected shell, portability limits, checks actually run, test fixture
scope, and remaining risks.

## 6. Use CI when it exists

First detect whether the work is inside a Git repository with a configured
hosting/CI workflow. If an existing CI job is present, update or use it so that it
installs a pinned or platform-supported ShellCheck version. Run ShellCheck against
every tracked shell script, including scripts without a `.sh` suffix when their
shebang identifies Bash or another shell. Make the job fail on ShellCheck
findings. Keep syntax checks and runtime tests as separate CI steps; ShellCheck
cannot prove runtime behavior.

Do not attempt to run Git CI from a directory that is not a Git repository.
Do not create a workflow merely because a local script was requested, unless CI
setup is in scope or the user asks for it. In that case, recommend the workflow
and explain what the user must commit and push. Local absence of ShellCheck is
an environment limitation: report verification as blocked rather than silently
skipping it or claiming the script is clean.

See `references/ATTRIBUTION.md` for attribution and source snapshots used to synthesize
this skill.
