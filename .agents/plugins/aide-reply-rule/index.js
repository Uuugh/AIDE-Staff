// aide-reply-rule: keeps assistant replies inside the reply rules of the aide-assistant skill.
// Plugin.define in @opencode/plugin returns its argument, so a plain object is enough here.
import { spawn } from "node:child_process";
import { appendFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

// Folder of this file; the checker script and the log helper are found from here.
const HERE = dirname(fileURLToPath(import.meta.url));
// The checker owns the limits (D119); this plugin never repeats them.
const CHECKER = process.env.AIDE_REPLY_CHECK || join(HERE, "..", "..", "skills", "aide-assistant", "scripts", "reply-check.sh");
const LOGGER = join(HERE, "log_warning.py");
// Metadata flag that marks a correction this plugin sent.
export const FLAG = "aideReplyRule";
// Most corrections sent for one user message.
export const MAX_CORRECTIONS = 2;
// One short line added to every model request; it points at the skill, not at numbers.
export const REMINDER = "Reply rules: follow section 1 of the aide-assistant skill. Keep replies short.";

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

// Check a reply with reply-check.sh; return the problem lines, empty when the reply is fine.
export async function checkReply(text) {
  const r = await run("sh", [CHECKER], text);
  return r.code === 1 ? r.out.trim() : "";
}

// Write one warning row (event reply_rule) to job_history through staffdb_v2.log().
export function logWarning(text) {
  return run("python3", ["-I", LOGGER], text);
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

export default {
  id: "aide-reply-rule",
  async setup(ctx) {
    // Per session: which user message we count for, and how many corrections went out.
    const state = new Map();

    // Context hook: add the reminder as a system part { type, text } (SystemPart, messages.d.ts:15-20).
    await ctx.session.hook("context", (event) => {
      event.system = [...event.system, { type: "text", text: REMINDER }];
    });

    // Idle hook: check the last reply, log a warning, and send at most 2 corrections per user message.
    await ctx.session.hook("experimental.idle", async (event) => {
      const sessionID = event.sessionID;
      const messages = await ctx.session.context({ sessionID });
      const userId = lastUserId(messages);
      const reply = lastReplyText(messages);
      trace("idle", { sessionID, n: messages.length, types: messages.map((m) => m.type).join(","), reply: reply.slice(0, 80) });
      if (!reply) return;
      const problems = await checkReply(reply);
      trace("checked", { problems });
      if (!problems) return;
      let s = state.get(sessionID);
      if (!s || s.userId !== userId) {
        s = { userId, count: 0 };
        state.set(sessionID, s);
      }
      await logWarning(problems);
      if (s.count >= MAX_CORRECTIONS) return;
      s.count += 1;
      await ctx.session.prompt({
        sessionID,
        text: "Your last reply broke the reply rules. Rewrite it so it follows them:\n" + problems,
        metadata: { [FLAG]: true },
        delivery: "queue",
      });
    });
  },
};
