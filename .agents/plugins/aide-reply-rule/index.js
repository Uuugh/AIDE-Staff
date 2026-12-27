// aide-reply-rule: keeps assistant replies inside the reply rules of the aide-assistant skill.
// Plugin.define in @opencode/plugin returns its argument, so a plain object is enough here.
import { spawn } from "node:child_process";
import { appendFileSync, existsSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

// Folder of this file; the checker script and the log helper are found from here.
const HERE = dirname(fileURLToPath(import.meta.url));
// Default checker path. No checker exists today (reply-check.sh was deleted in cf57288), so a run fails loudly.
const DEFAULT_CHECKER = join(HERE, "..", "..", "skills", "aide-assistant", "scripts", "reply-check.sh");
const LOGGER = join(HERE, "log_warning.py");
// Metadata flag that marks a correction this plugin sent.
export const FLAG = "aideReplyRule";
// Most corrections sent for one user message.
export const MAX_CORRECTIONS = 2;
// Most sessions kept in the state map; the oldest one is dropped first.
export const MAX_SESSIONS = 100;
// One short line added to every model request; it points at the skill, not at numbers.
export const REMINDER = "Reply rules: follow section 1 of the aide-assistant skill. Keep replies short.";

// Path of the checker; read at each call so a test or the user can change AIDE_REPLY_CHECK.
export function checkerPath() {
  return process.env.AIDE_REPLY_CHECK || DEFAULT_CHECKER;
}

// Append one JSON line to the file named by AIDE_REPLY_TRACE; does nothing when it is unset.
function trace(what, data) {
  if (process.env.AIDE_REPLY_TRACE) appendFileSync(process.env.AIDE_REPLY_TRACE, JSON.stringify({ what, ...data }) + "\n");
}

// Run a command with text on stdin; resolve with its exit code and stdout.
function run(cmd, args, input) {
  return new Promise((resolve) => {
    const p = spawn(cmd, args, { stdio: ["pipe", "pipe", "ignore"] });
    let out = "";
    p.stdout.on("data", (d) => (out += d));
    p.on("error", () => resolve({ code: -1, out: "" }));
    p.on("close", (code) => resolve({ code, out }));
    p.stdin.on("error", () => {});
    p.stdin.end(input);
  });
}

// Check a reply with the checker. Returns { ok, problems, error }.
// Exit 0 is a clean reply, exit 1 prints the problem lines, anything else is a broken checker.
export async function checkReply(text) {
  const path = checkerPath();
  // A missing checker is an error, never "no problems".
  if (!existsSync(path)) return { ok: false, problems: "", error: "reply checker missing: " + path };
  const r = await run("sh", [path], text);
  if (r.code === 0) return { ok: true, problems: "", error: "" };
  if (r.code === 1) return { ok: true, problems: r.out.trim(), error: "" };
  // A crash, a signal or a spawn failure is also an error.
  return { ok: false, problems: "", error: "reply checker failed (exit " + r.code + "): " + path };
}

// Write one row (event reply_rule) to job_history through staffdb_v2.log(); level is warning or error.
// Returns { ok, error }: a failed write is reported, never dropped.
export async function logWarning(text, level = "warning") {
  const r = await run("python3", ["-I", LOGGER, level], text);
  if (r.code === 0) return { ok: true, error: "" };
  return { ok: false, error: "reply log write failed (exit " + r.code + ")" };
}

// Say a failure on stderr and in the trace, so it is never silent.
function loud(message) {
  process.stderr.write("aide-reply-rule: " + message + "\n");
  trace("error", { message });
}

// Store one session entry; when the map is over MAX_SESSIONS drop the oldest entries.
export function remember(state, sessionID, value) {
  // Delete first so a re-set session moves to the newest place.
  state.delete(sessionID);
  state.set(sessionID, value);
  while (state.size > MAX_SESSIONS) state.delete(state.keys().next().value);
}

// Join the text parts of the newest finished assistant message; "" if there is none.
export function lastReplyText(messages) {
  for (let i = messages.length - 1; i >= 0; i--) {
    const m = messages[i];
    if (m.type !== "assistant") continue;
    if (m.time && m.time.completed === undefined) continue;
    return (m.content || []).filter((p) => p.type === "text").map((p) => p.text).join("\n");
  }
  return "";
}

// ID of the newest user message that is not one of our own corrections; "" if none.
export function lastUserId(messages) {
  for (let i = messages.length - 1; i >= 0; i--) {
    const m = messages[i];
    if (m.type === "user" && !(m.metadata && m.metadata[FLAG])) return m.id;
  }
  return "";
}

// The plugin object OpenCode loads; setup registers the two hooks.
export default {
  id: "aide-reply-rule",
  // Called once with the OpenCode ctx; keeps the per-session state and adds the hooks.
  async setup(ctx) {
    // Per session: which user message we count for, and how many corrections went out.
    const state = new Map();

    // Context hook: add the reminder as a system part { type, text } (SystemPart, messages.d.ts:15-20).
    await ctx.session.hook("context", (event) => {
      event.system = [...event.system, { type: "text", text: REMINDER }];
    });

    // Idle hook: check the last reply, log a warning, and send at most MAX_CORRECTIONS corrections per user message.
    await ctx.session.hook("experimental.idle", async (event) => {
      const sessionID = event.sessionID;
      const messages = await ctx.session.context({ sessionID });
      const userId = lastUserId(messages);
      const reply = lastReplyText(messages);
      trace("idle", { sessionID, n: messages.length, types: messages.map((m) => m.type).join(","), reply: reply.slice(0, 80) });
      if (!reply) return;
      const result = await checkReply(reply);
      trace("checked", { problems: result.problems, error: result.error });
      // A broken checker is loud: stderr, trace and an error row in job_history.
      if (result.error) {
        loud(result.error);
        const w = await logWarning(result.error, "error");
        if (!w.ok) loud(w.error);
        return;
      }
      if (!result.problems) return;
      let s = state.get(sessionID);
      if (!s || s.userId !== userId) {
        s = { userId, count: 0 };
      }
      remember(state, sessionID, s);
      // Read the log result: a failed write is reported.
      const w = await logWarning(result.problems);
      if (!w.ok) loud(w.error);
      if (s.count >= MAX_CORRECTIONS) return;
      s.count += 1;
      await ctx.session.prompt({
        sessionID,
        text: "Your last reply broke the reply rules. Rewrite it so it follows them:\n" + result.problems,
        metadata: { [FLAG]: true },
        delivery: "queue",
      });
    });
  },
};
