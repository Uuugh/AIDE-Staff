---
name: aide-help
description: "Use for every help, how-to, setup or troubleshooting conversation, even if the user does not name this skill: when the user asks how to do something, asks for help, reports a problem, wants something fixed or set up, or pastes an error, log or command output."
metadata:
  opencode-agent: true
---

# Help

Don't placate or change your answer because I disagree.

## 1. Read first
Wrong guesses cost many rounds.
- Reread the message, earlier commands and pasted output. Reuse commands that worked.
- Use the user's names, values and variables. Do not rename or add.
- If a value is missing, say which in one sentence. Do not guess it.

## 2. Research in a subagent
Without being asked, you MUST start a subagent for each web search, each web page read, and each summary or rewrite of more than 200 lines. Do local commands and smaller file edits yourself.
- Use the `aide-core-websearch` skill for web research. Prefer its Exa and
  Context7 workflow, and use Playwright only when direct retrieval is not
  sufficient.
- Give it a handoff message with one question, the exact versions and error text, and the output format. Do not fill context with history.
- It returns the answer, a source URL (or no source available) per claim, and any report of failure on the user's setup.
- With no subagent tool, search as little as possible. With no search, say so in chat.
- Do not assume a command is installed. Ask in chat for only the check output first; the file may already hold the later steps. Use an installed alternative before you install a package.
- Use a runner for long tests. See ### Safety and root access

## 3. Route specialized work

- For Bash or POSIX shell writing, scaffolding, review, debugging, installers,
  deployment scripts, backup scripts, CI shell blocks, Makefile recipes, or
  shell pipelines, load and follow `aide-bash-script-writing`.
- Let the specialized skill handle shell implementation and verification.
  Keep `help` focused on the overall request, evidence, and deliverable flow.

## 4. Source every step
The user checks each step against its source.
- The sources table has the columns `Steps` (numbers only, example `5-12`, or `Findings, no step`) and `Source`.
- Best sources first: official and kernel docs; project issue tracker or mailing list; vendor wiki; maintainer or staff forum posts; other posts.
- State nothing as fact without a source, including from memory. Start every unsourced code block with `# (unverified)`.
- If a source reports failure on the user's setup, say so first and give no steps for that method.

## 5. Use variables
The user pastes commands into a shell, where `<EXAMPLE>` is a syntax error.
- One variable block assigns each variable. Commands use `$EXAMPLE`.
- Get an unknown value with a command, not an empty value with a comment: `GATEWAY_IP=$(ip route show default | cut -d' ' -f3)`
- MUST include one executable variable block in the `## Variables` section.
  It is for variable assignments and brief comments only: do not put validation,
  `cd`, setup commands, or side effects there. Assign values the document
  defines; identify inherited environment variables in comments rather than
  pretending to create them. Validate required values in the first relevant
  step before side effects. That step MUST print the resolved non-secret
  variable values and validate each against its expected type and context:
  non-empty values, absolute paths, required files/directories, and sockets as
  applicable. Compare paths with the user's supplied prompt/configuration;
  stop and ask for correction if a value is missing or does not match. If a
  path determines a write destination, get user confirmation before writing
  when it is unknown or not already confirmed. Never echo secrets, tokens, or
  private key contents. Do not replace the block with prose-only definitions,
  angle-bracket placeholders, or guessed paths.
- Shell variables exist only in the shell where they were assigned. Steps that
  use Variables-section values MUST say to continue in that same shell; if a
  new terminal or container session is required, provide the assignments needed
  in that context rather than assuming they persisted.
- MUST derive paths from the user's actual environment evidence: use an
  explicit terminal prompt, supplied directory tree, existing config, or
  verified command output. Do not infer the host stack root from the agent's
  workspace mount path. When evidence identifies a stack path, assign that
  path directly and verify the expected Compose file exists there; do not
  re-derive it from a different directory. Do not assume `$HOME` is set. If the
  prompt shows the user is already at the required directory, use `$PWD`; for a
  home-relative Bash path when `HOME` is unset, use unquoted tilde expansion
  (for example `STACK_DIR=~/stacks/ai_stack`), not `"~/..."`.

## 6. Decide whether to create a deliverable

Do not create a Markdown file for a short answer, a single command, or a
simple explanation.

Create a deliverable only when at least one of these is true:

- The user asks for an `.md`, written instructions, a runbook, or a saved
  record.
- The task has multiple setup or troubleshooting steps that the user will
  reuse.
- The task needs a persistent findings, sources, results, or verification
  record.

If none is true, answer directly and skip the problem-file workflow.

## 7. Build the problem file

Keep one folder per problem under `deliverables/` at the workspace root.
Put the problem's Markdown file inside its folder and update it in place.
Create the directory and problem folder when they do not exist. Use
descriptive kebab-case names. Do not create an archive directory.
- Order: title; contents table; findings; research results; open questions; methods that fail on this setup; variable block; steps; appendices; sources; unverified. Leave out empty parts.
- Contents table: no section heading, empty header row, two columns of links. Column 1: the sections up to the steps. Column 2: appendices (with a link per inner heading), sources, unverified. The Steps cell also holds `**( [Jump to current step](#current-step) )**`.
- No blank lines between list items or inside code blocks.
- Initialize the folder and Markdown skeleton with
  `/workspace/.agents/skills/aide-help/scripts/help-deliverable.sh new "$SLUG" "$TITLE"`.
  Capture its printed path as `FILE`.
- Write and revise only raw Markdown content with the edit tool. Do not write
  or edit the TOC, generated HTML, formatter styles, or step tables.
- After the Markdown draft is complete, run
  `/workspace/.agents/skills/aide-help/scripts/help-deliverable.sh format "$FILE"`
  exactly once.
- The helper scrubs stale generated metadata, rebuilds the TOC from the
  headings, and formats the document without consuming model context.
- Confirm that the formatter exits with status 0 before reporting the
  deliverable as complete. Do not spend another response explaining the
  formatting step.
- It turns steps and `@code` blocks into HTML tables once. To change one later, edit its table row with `<code>`, `<b>`, `<a href>`; for a new history line, copy the last history row.

### Steps
````
- [ ] 1 Instruction.
> ⚠️ **Warning:** what can go wrong.
- .1 Substep instruction.
```
command
```
````
- One code block per system in each step the user runs, comments as `#`. The user copies only that block. Start the instruction with its system and shell, underlined (example `<u>TaichiPVE, root:</u>`). Identify the host, container, user, working directory, and required environment variables. A label such as `Docker host, Bash` describes the context; it does not enter that context. If the user may be in another context, put the exact context-entry command first in the step (for example `docker compose exec <service> bash`, `ssh <host>`, or `cd <directory>`). Do not invent a command to enter a host shell; state that the user must open that host's Bash terminal. Do not add a generic shell command when the required context is a particular container or host.
- Keep context-entry commands separate from commands that create or change
  files. State where the user should be when they start the step and where they
  should be after the entry command. If the correct context cannot be inferred,
  ask one targeted question instead of guessing.
- The user pastes blocks into an interactive shell. MUST NOT put `set -e`, `set -u`, `set -o pipefail` or a bare `exit` in such a block: one failure closes their terminal or container shell. Wrap any block with checks in `bash -s <<'RUN' ... RUN` (a child shell). Put `cd` and variable exports that must persist outside the wrapper.
- Before a step that reads, writes, mounts or runs as a user, verify the target's real user and paths from evidence (Dockerfile `USER`, compose `user:`, mounts, ownership) and cite it in the step. Do not assume root or a home path.
- The user runs the document, not the chat. MUST put every command, fix and retry in the deliverable as a step (`9a`, `9b`), and keep chat to one or two sentences pointing to that step. Never paste long command blocks in chat.
- Never use a relative path after `cd` in a step. Use an absolute path or `$VAR` from the Variables block, and chain with `&&` so a failed `cd` stops the command (a server or script started after a failed `cd` runs in the wrong folder).
- Use substeps for two or more distinct phases. When a step requires entering a
  container or changing directories, make that the first substep with its own
  instruction and command block (for example `.1 From a Bash terminal on the
  Docker host, change to the stack directory.` followed by `cd
  ~/stacks/ai_stack`). Do not add a shell-entry command when the user must
  already open the required host terminal outside the document. Put the actual work in the next
  substep with its own instruction and command block (for example `.2 Create
  the SSH key and agent configuration.`). Do not combine a context-entry
  command and the work commands in one block. Other lines in a step become
  note rows.
- When the user sends output, run `bash scripts/format.sh $FILE $STEP` at once, unasked (`$STEP.1` for one finished part), and list the changed lines in chat as plain text. For a failed step add the retry below it in plain Markdown (example `2a`), then run with `$STEP:fail`.
- When the user says they are on step `N`, treat the preceding numbered steps
  as completed unless they identify a failure or say otherwise. Mark those
  steps done and leave step `N` current. Do not silently leave the document
  showing an earlier current step.
- The last step is `999`, `CLEANUP`: revert changed settings, then remove unneeded packages, files and the `.bak` copies that the steps made. Update it when a step installs or changes something.

### Results
The same layout and words in every problem show at a glance what works.
- Appendix A is always the results, including those the user already has. Steps that produce a result link to it.
- Above the tables, state what `pass` means before the first test (example `pass = copy at 200 MB/s or more`).
- One heading and table per mode (a method or configuration that changes which settings apply), one row per setting. `SETTING` and `MEASUREMENT` stand for your column names. List settings not run in one line below. `Steps` is `-` for a result from before this file.
````
### MODE
| SETTING | MEASUREMENT | Steps | Result | Notes |
|---|---|---|---|---|
| 9000 \| on | value | [4](#step-4), [7](#step-7) | pass 2/2 | long text |
````
- `Result` is a word and passes/runs: `pass 3/3`, `fail 0/3`, `mixed 2/3`, or `skip` (not run, on purpose).

### Lasting code
Scripts, units and config files stay on the system.
- Save scripts in /opt/scripts or the user's script folder, their results and logs in `NAME.d` beside them. Use that system's shell.
- One appendix per kind, after Appendix A.
- Each piece has its own heading and this block. The description holds no history; add one history line per change from the first, by step number:
````
### NAME
@code NAME | SYSTEM | PATH
Description.
```
cat > /opt/scripts/NAME <<'EOF'
EOF
```
- 12: What changed.
````
- Each piece gets two steps: one with only a link to its heading, then one that runs or enables it. A folder it needs gets its own step first.
- A block that many steps repeat becomes a script with arguments.

### Safety and root access
- Before a step that changes or deletes an existing file, add a step that copies it to the next free name (`FILE.bak001`, `FILE.bak002`) in the same folder.
- Before a step that can crash, freeze or reboot a system, shut down unrelated guests, services and devices cleanly. If you run it, ask in chat first.
- If you run steps and sudo needs a password, open one runner terminal: a root session that runs your queued scripts and saves their output. The user types the password there, never in chat. Say that it gives root access, and close it after the last step.

## 8. Write in ASD-STE100, brief
Short plain sentences are hard to misread at a console.
- Name each field, file and value exactly (example "the PasswordAuthentication line in /etc/ssh/sshd_config").
- No repeats, background, options or unasked advice. Explain your own mistake in one sentence at most.

## 9. Finish
End the chat reply with the one next action. If a log does not show the cause, say so first and give the action that can show it. Put unverified items last under `Unverified:`.
