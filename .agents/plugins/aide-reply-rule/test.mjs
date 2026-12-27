// Fake-ctx test for aide-reply-rule. No model, no real staff.db. Run: node test.mjs
import assert from "node:assert/strict";
import { mkdtempSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { execFileSync } from "node:child_process";

// Temporary state dir, set before the plugin spawns anything.
const dir = mkdtempSync(join(tmpdir(), "reply-rule-"));
process.env.AIDE_STATE_DIR = dir;
const plugin = (await import("./index.js")).default;

// Build a fake ctx: records hooks and prompts, serves canned messages.
const hooks = {};
const prompts = [];
let messages = [];
const ctx = {
  session: {
    hook: async (name, fn) => { hooks[name] = fn; },
    context: async () => messages,
    prompt: async (p) => { prompts.push(p); },
  },
};
await plugin.setup(ctx);

// Message builders.
const user = (id) => ({ type: "user", id, text: "hi" });
const asst = (text) => ({ type: "assistant", time: { completed: 1 }, content: [{ type: "text", text }] });
const bad = "One? Two?";

// Context hook adds one system part of the SystemPart shape.
const ev = { system: [{ type: "text", text: "base" }] };
hooks.context(ev);
assert.equal(ev.system.length, 2);
assert.equal(ev.system[1].type, "text");

// Good reply: nothing sent.
messages = [user("u1"), asst("Short and fine.")];
await hooks["experimental.idle"]({ sessionID: "s" });
assert.equal(prompts.length, 0);

// Bad reply: corrections sent, capped at 2 for the same user message.
messages = [user("u2"), asst(bad)];
for (let i = 0; i < 4; i++) await hooks["experimental.idle"]({ sessionID: "s" });
assert.equal(prompts.length, 2);
assert.equal(prompts[0].metadata.aideReplyRule, true);

// A new user message resets the count.
messages = [user("u3"), asst(bad)];
await hooks["experimental.idle"]({ sessionID: "s" });
assert.equal(prompts.length, 3);

// Our own correction does not count as a new user message.
messages = [user("u3"), asst(bad), { type: "user", id: "c", metadata: { aideReplyRule: true } }, asst(bad)];
await hooks["experimental.idle"]({ sessionID: "s" });
assert.equal(prompts.length, 4);

// Warning rows are read back from job_history in the temporary DB.
const py = "import sqlite3,sys;c=sqlite3.connect(sys.argv[1]);print(c.execute(\"select count(*),min(level),min(event),min(actor) from job_history where event='reply_rule'\").fetchone())";
const row = execFileSync("python3", ["-I", "-c", py, join(dir, "staff.db")]).toString().trim();
assert.match(row, /^\(\d+, 'warning', 'reply_rule', 'reply-rule'\)$/);
console.log("PASS aide-reply-rule: " + row);
