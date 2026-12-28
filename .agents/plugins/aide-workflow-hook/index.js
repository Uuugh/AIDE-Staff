// aide-workflow-hook: makes the aide-assistant run its own workflow.
// It puts the workflow and the open jobs into every model request of that agent,
// and it denies the actions that the workflow forbids. Other agents are not touched.
import { spawn } from "node:child_process";
import { dirname, isAbsolute, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";

// Folder of this file; the office root is three folders up (.agents/plugins/NAME).
const HERE = dirname(fileURLToPath(import.meta.url));
const OFFICE_ROOT = resolve(HERE, "..", "..", "..");
// Only sessions of this agent are checked and changed.
export const AGENT = "aide-assistant";
// Scripts the hook calls; found from the office root, never from a fixed workspace path (R231).
const WORKFLOW_TREE = join(OFFICE_ROOT, ".agents/skills/aide-manager-skill-workflow/scripts/workflow-tree.sh");
const RUN_JOB = join(OFFICE_ROOT, ".agents/skills/aide-core-skill-run-job/scripts/run_job.py");
// Most sessions kept in the state map; the oldest one is dropped first.
export const MAX_SESSIONS = 100;
// Time limit for one script call, in milliseconds.
const CALL_TIMEOUT_MS = 20000;
// The last line of the injected block; it tells the model what to do first.
export const FIRST_LINE = "Restate the request, then run the workflow step by step.";
// Names of the shell tool in OpenCode (v2 calls it "shell"; "bash" is kept for older names).
export const SHELL_TOOLS = ["shell", "bash"];
// Raw git commands that change the main checkout (checkout, switch, reset, stash, branch -d/-D, worktree remove).
export const RAW_GIT = /\bgit\s+(?:checkout|switch|reset|stash)\b|\bgit\s+branch\s+-[dD]\b|\bgit\s+worktree\s+remove\b/;

// Run a command with an optional stdin text and a time limit; resolve with its exit code and stdout.
// A spawn failure or a timeout resolves with code -1, so a caller can report it.
export function run(cmd, args, { cwd = OFFICE_ROOT, input = "" } = {}) {
  return new Promise((resolvePromise) => {
    const p = spawn(cmd, args, { cwd, stdio: ["pipe", "pipe", "ignore"] });
    let out = "";
    // Stop the child if it takes too long; the caller then sees code -1.
    const timer = setTimeout(() => p.kill("SIGKILL"), CALL_TIMEOUT_MS);
    p.stdout.on("data", (d) => (out += d));
    p.on("error", () => { clearTimeout(timer); resolvePromise({ code: -1, out: "" }); });
    p.on("close", (code) => { clearTimeout(timer); resolvePromise({ code: code === null ? -1 : code, out }); });
    p.stdin.on("error", () => {});
    p.stdin.end(input);
  });
}

// Text of the workflow chain of the aide-assistant: the top file and its own steps, in number order.
// A failed call is written into the text, so the model sees that the workflow could not be read.
export async function workflowText() {
  const r = await run("sh", [WORKFLOW_TREE, "show", AGENT]);
  if (r.code !== 0) return "(workflow could not be read: workflow-tree.sh exit " + r.code + ")";
  return r.out.trim();
}

// Output of run_job.py list: the open jobs. A failed call is written into the text too.
export async function openJobsText() {
  const r = await run("python3", ["-I", RUN_JOB, "list"]);
  if (r.code !== 0) return "(open jobs could not be listed: run_job.py exit " + r.code + ")";
  return r.out.trim();
}

// Extension point for the factcheck skill (Job 213, branch task/factcheck). Not on main yet, so it adds nothing.
// When it lands, this function should return the output of its script.
export async function factcheckText() {
  return "";
}

// The whole block put into the model context for an aide-assistant session.
export async function contextBlock() {
  const [flow, jobs, fact] = await Promise.all([workflowText(), openJobsText(), factcheckText()]);
  const parts = [
    "Workflow of aide-assistant (its steps, in order; [gate] marks a step that waits for a check):",
    flow,
    "Open jobs (run_job.py list):",
    jobs,
  ];
  if (fact) parts.push(fact);
  parts.push(FIRST_LINE);
  return parts.join("\n");
}

// Is this agent name the aide-assistant? Only then the hook acts.
export function isAssistant(agent) {
  return agent === AGENT;
}

// Read the git facts of one folder: root, git dir, common dir, branch, and whether it is the main checkout.
// The main checkout is not a linked worktree (git dir equals common dir) and its branch is main.
export async function gitInfo(dir) {
  const top = await run("git", ["-C", dir, "rev-parse", "--path-format=absolute", "--show-toplevel", "--git-dir", "--git-common-dir"]);
  if (top.code !== 0) return { root: "", isMain: false, error: "not a git folder: " + dir };
  const [root, gitDir, commonDir] = top.out.trim().split("\n");
  const br = await run("git", ["-C", dir, "rev-parse", "--abbrev-ref", "HEAD"]);
  const branch = br.code === 0 ? br.out.trim() : "";
  return { root, gitDir, commonDir, branch, isMain: gitDir === commonDir && branch === "main" };
}

// Folder a shell command really works in: the last "cd DIR" of the command if it has one, else the given folder.
// Relative cd targets are joined to the given folder.
export function commandFolder(command, workdir) {
  let target = "";
  const re = /(?:^|[;&|]\s*)cd\s+("?)([^"\s;&|]+)\1/g;
  let m;
  while ((m = re.exec(command)) !== null) target = m[2];
  if (!target) return workdir;
  return isAbsolute(target) ? target : resolve(workdir, target);
}

// The reason a shell command must be denied, or "" if it may run.
// Each reason names the workflow step it comes from. `state` holds the last user message and the read count.
export async function bashDenial(command, workdir, state) {
  const folder = commandFolder(command, workdir);
  // Raw git that changes the main checkout: work happens in your own worktree instead.
  if (RAW_GIT.test(command)) {
    const info = await gitInfo(folder);
    if (info.isMain) return "workflow step 2000 (Do the work): raw git that changes the main checkout is not allowed; make a worktree with git worktree add -b task/NAME ../AIDE-Staff-NAME main and work there";
  }
  // Dispatch with a model: dispatch picks the model itself (R258) unless the user named one.
  if (/run_job\.py[^\n]*\bdispatch\b/.test(command) && /--model\b/.test(command) && !/\bmodel\b/i.test(state.lastUser)) {
    return "workflow step 3 (Dispatch the job): run_job.py dispatch picks the model itself (R258); drop --model, or say the word model in your message";
  }
  // Dispatch output piped through a filter: the output must be read whole.
  if (/run_job\.py[^\n]*\bdispatch\b[^\n]*\|\s*(?:head|cut|grep)\b/.test(command)) {
    return "workflow step 3 (Dispatch the job): do not pipe dispatch output through head, cut or grep; read the whole output";
  }
  // Gate passes, judges and closes need a check first: a read or a command in this session since the last user message.
  if (/run_job\.py\s+(?:step_gate\s+\S+\s+pass|judge\b|close\b)/.test(command) && state.reads === 0) {
    return "workflow step 4 (At each gate, check the work yourself): read a file or run a check for this job before you pass, judge or close it";
  }
  // A merge needs the word merge in the user's last message.
  if (/commit\.sh\s+task\s+merge\b/.test(command) && !/\bmerge\b/i.test(state.lastUser)) {
    return "workflow step 6 (When the user says merge): merge only when the user's last message says merge";
  }
  return "";
}

// Store one session entry; when the map is over MAX_SESSIONS drop the oldest entries.
export function remember(state, sessionID, value) {
  // Delete first so a re-set session moves to the newest place.
  state.delete(sessionID);
  state.set(sessionID, value);
  while (state.size > MAX_SESSIONS) state.delete(state.keys().next().value);
}

// Text of the user's message from a prompt event: the text field of the prompt, "" if none.
export function promptText(event) {
  return (event && event.prompt && event.prompt.text) || "";
}

// The plugin object OpenCode loads; setup registers the three hooks.
export default {
  id: "aide-workflow-hook",
  // Called once with the OpenCode ctx; keeps per-session facts and adds the hooks.
  async setup(ctx) {
    // Per session: the agent name, the last user message text, and how many reads or commands ran since then.
    const state = new Map();
    // The session folder: where the plugin was loaded; used when a call gives no workdir.
    const folderOf = () => ctx.location.directory;

    // Prompt hook: remember the text of each user message; a new message resets the read count.
    await ctx.session.hook("prompt", (event) => {
      const id = event.sessionID;
      if (!id) return;
      remember(state, id, { agent: (state.get(id) || {}).agent || "", lastUser: promptText(event), reads: 0 });
    });

    // Context hook: for an aide-assistant session, add the workflow, the open jobs and the first line to the request.
    await ctx.session.hook("context", async (event) => {
      const id = event.sessionID;
      const old = state.get(id) || { agent: "", lastUser: "", reads: 0 };
      remember(state, id, { ...old, agent: event.agent });
      if (!isAssistant(event.agent)) return;
      const text = await contextBlock();
      // The model reads the last user message, not the system part (a real run showed the system part does not reach it).
      const messages = Array.isArray(event.messages) ? event.messages : [];
      const lastUser = [...messages].reverse().find((m) => m.role === "user");
      if (lastUser && Array.isArray(lastUser.content)) lastUser.content.push({ type: "text", text });
      // Log line so a real run shows the injection happened, with its size.
      process.stderr.write("aide-workflow-hook: context injected into " + id + " (" + text.length + " chars)\n");
    });

    // Tool hook: deny the forbidden shell commands of an aide-assistant session; count reads and commands for the gate check.
    await ctx.tool.hook("execute.before", async (event) => {
      const id = event.sessionID;
      const s = state.get(id);
      // Debug line (set AIDE_WORKFLOW_HOOK_DEBUG=1): the event keys, the input keys and what the session lookup found.
      if (process.env.AIDE_WORKFLOW_HOOK_DEBUG) process.stderr.write("aide-workflow-hook debug: tool=" + event.tool + " keys=" + Object.keys(event).join(",") + " input=" + Object.keys(event.input || {}).join(",") + " found=" + JSON.stringify(s) + "\n");
      // The agent comes from the event, or from the session facts the context hook kept.
      const agent = event.agent || (s ? s.agent : "");
      if (!isAssistant(agent)) return;
      const facts = s || { agent, lastUser: "", reads: 0 };
      if (!s) remember(state, id, facts);
      if (SHELL_TOOLS.includes(event.tool)) {
        const command = String((event.input && event.input.command) || "");
        const workdir = (event.input && event.input.workdir) || folderOf();
        const reason = await bashDenial(command, workdir, facts);
        if (reason) {
          // The denial is loud: stderr, and the reason is the error the model sees.
          process.stderr.write("aide-workflow-hook: denied: " + reason + "\n");
          throw new Error("aide-workflow-hook denied this command: " + reason);
        }
      }
      if (event.tool === "read" || SHELL_TOOLS.includes(event.tool)) facts.reads += 1;
    });
  },
};
