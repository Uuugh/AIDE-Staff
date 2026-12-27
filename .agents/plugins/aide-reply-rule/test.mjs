// Fake-ctx test for aide-reply-rule. No model, no real staff.db. Run: node test.mjs
import assert from "node:assert/strict";
import { mkdtempSync, writeFileSync, chmodSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { execFileSync } from "node:child_process";

// Temporary state dir, set before the plugin spawns anything.
const dir = mkdtempSync(join(tmpdir(), "reply-rule-"));
process.env.AIDE_STATE_DIR = dir;

// A fake checker: exit 1 with one problem line when the reply has "? " twice, else exit 0.
const fake = join(dir, "fake-check.sh");
writeFileSync(fake, '#!/bin/sh\nif grep -q "One? Two?"; then echo "two questions"; exit 1; fi\nexit 0\n');
chmodSync(fake, 0o755);
process.env.AIDE_REPLY_CHECK = fake;

const mod = await import("./index.js");
const plugin = mod.default;

// Capture stderr lines the plugin writes, so loud failures can be asserted.
const errors = [];
const realWrite = process.stderr.write.bind(process.stderr);
process.stderr.write = (s) => { errors.push(String(s)); return true; };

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

// Bad reply: corrections sent, capped at MAX_CORRECTIONS for the same user message.
messages = [user("u2"), asst(bad)];
for (let i = 0; i < 4; i++) await hooks["experimental.idle"]({ sessionID: "s" });
assert.equal(prompts.length, mod.MAX_CORRECTIONS);
assert.equal(prompts[0].metadata.aideReplyRule, true);

// A new user message resets the count.
messages = [user("u3"), asst(bad)];
await hooks["experimental.idle"]({ sessionID: "s" });
assert.equal(prompts.length, 3);

// Our own correction does not count as a new user message.
messages = [user("u3"), asst(bad), { type: "user", id: "c", metadata: { aideReplyRule: true } }, asst(bad)];
await hooks["experimental.idle"]({ sessionID: "s" });
assert.equal(prompts.length, 4);

// Finding 1: the state map stays under MAX_SESSIONS and keeps the newest sessions.
const m = new Map();
for (let i = 0; i < mod.MAX_SESSIONS + 50; i++) mod.remember(m, "s" + i, { i });
assert.equal(m.size, mod.MAX_SESSIONS);
assert.equal(m.has("s0"), false);
assert.equal(m.has("s" + (mod.MAX_SESSIONS + 49)), true);

// Finding 2: checker results are told apart: clean, problems, crash and missing.
assert.deepEqual(await mod.checkReply("fine"), { ok: true, problems: "", error: "" });
assert.equal((await mod.checkReply(bad)).problems, "two questions");
const crash = join(dir, "crash.sh");
writeFileSync(crash, "#!/bin/sh\nexit 3\n");
process.env.AIDE_REPLY_CHECK = crash;
const crashed = await mod.checkReply("x");
assert.equal(crashed.ok, false);
assert.match(crashed.error, /failed \(exit 3\)/);
process.env.AIDE_REPLY_CHECK = join(dir, "no-such-checker.sh");
const missing = await mod.checkReply("x");
assert.equal(missing.ok, false);
assert.match(missing.error, /missing/);

// Finding 2 in the hook: a missing checker sends no correction, but says so loudly and logs an error row.
const before = prompts.length;
errors.length = 0;
messages = [user("u9"), asst(bad)];
await hooks["experimental.idle"]({ sessionID: "t" });
assert.equal(prompts.length, before);
assert.ok(errors.some((e) => /reply checker missing/.test(e)), "stderr names the missing checker");

// The default checker path is missing in this repo today, so the plugin fails loudly with no override.
delete process.env.AIDE_REPLY_CHECK;
assert.match((await mod.checkReply("x")).error, /missing/);

// Finding 3: a failed log write is returned and reported, not lost.
process.env.AIDE_REPLY_CHECK = fake;
const goodState = process.env.AIDE_STATE_DIR;
const blocker = join(dir, "not-a-dir");
writeFileSync(blocker, "x");
process.env.AIDE_STATE_DIR = join(blocker, "sub");
const lost = await mod.logWarning("x");
assert.equal(lost.ok, false);
errors.length = 0;
messages = [user("u10"), asst(bad)];
await hooks["experimental.idle"]({ sessionID: "u" });
assert.ok(errors.some((e) => /log write failed/.test(e)), "stderr names the failed log write");
process.env.AIDE_STATE_DIR = goodState;

process.stderr.write = realWrite;

// Warning and error rows are read back from job_history in the temporary DB.
const py = "import sqlite3,sys;c=sqlite3.connect(sys.argv[1]);print(c.execute(\"select sum(level='warning'),sum(level='error'),min(event),min(actor) from job_history where event='reply_rule'\").fetchone())";
const row = execFileSync("python3", ["-I", "-c", py, join(dir, "staff.db")]).toString().trim();
assert.match(row, /^\([1-9]\d*, [1-9]\d*, 'reply_rule', 'reply-rule'\)$/);
console.log("PASS aide-reply-rule: " + row);
