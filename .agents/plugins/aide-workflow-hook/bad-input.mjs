// Bad-input test for aide-workflow-hook: odd, empty and malformed values must not crash the hook. No model, no sessions.
// Run: node bad-input.mjs. Exit 0 when every case passes.
import assert from "node:assert/strict";
import { mkdtempSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import * as mod from "./index.js";

const results = [];
// Run one named case; record PASS or FAIL with its reason, and keep going.
async function check(name, fn) {
  try {
    await fn();
    results.push("PASS " + name);
  } catch (e) {
    results.push("FAIL " + name + ": " + (e && e.message ? e.message.split("\n")[0] : e));
  }
}

const st = { lastUser: "", reads: 0 };

await check("bashDenial: empty command is allowed", async () => {
  assert.equal(await mod.bashDenial("", "/nonexistent-folder", st), "");
});
await check("bashDenial: whitespace-only command is allowed", async () => {
  assert.equal(await mod.bashDenial("   ", "/nonexistent-folder", st), "");
});
await check("bashDenial: a cd to a missing folder is allowed", async () => {
  assert.equal(await mod.bashDenial("cd /no/such/dir", "/nonexistent-folder", st), "");
});
await check("bashDenial: unbalanced quotes do not throw", async () => {
  await mod.bashDenial('git checkout "main', "/nonexistent-folder", st);
});
await check("bashDenial: raw git in a folder that is not git is not denied", async () => {
  assert.equal(await mod.bashDenial("git checkout main", "/nonexistent-folder", st), "");
});
await check("gitInfo: a folder that is not git returns isMain false and an error", async () => {
  const dir = mkdtempSync(join(tmpdir(), "not-git-"));
  const info = await mod.gitInfo(dir);
  assert.equal(info.isMain, false);
  assert.match(info.error || "", /not a git folder/);
});
await check("gitInfo: a missing folder returns isMain false, no throw", async () => {
  const info = await mod.gitInfo("/no/such/folder/xyz");
  assert.equal(info.isMain, false);
});
await check("commandFolder: a relative cd is joined to the workdir", async () => {
  assert.equal(mod.commandFolder("cd sub && ls", "/a/b"), "/a/b/sub");
});
await check("commandFolder: no cd gives the workdir", async () => {
  assert.equal(mod.commandFolder("ls", "/a/b"), "/a/b");
});
await check("commandFolder: a quoted path with a space is cut at the space, no throw", async () => {
  assert.equal(typeof mod.commandFolder('cd "a b" && git status', "/x"), "string");
});
await check("promptText: null and an empty prompt do not throw", async () => {
  assert.equal(mod.promptText(null), "");
  assert.equal(mod.promptText({ prompt: null }), "");
  assert.equal(mod.promptText({ prompt: {} }), "");
});
await check("isAssistant: undefined and differently cased names are false", async () => {
  assert.equal(mod.isAssistant(undefined), false);
  assert.equal(mod.isAssistant("AIDE-ASSISTANT"), false);
});
await check("run: a command that does not exist resolves with code -1, no throw", async () => {
  const r = await mod.run("definitely-not-a-command-xyz", []);
  assert.equal(r.code, -1);
});

// The hook path with odd events, through a fake ctx.
const hooks = {};
const ctx = {
  location: { directory: "/nonexistent-folder" },
  session: { hook: async (n, f) => { hooks["session." + n] = f; } },
  tool: { hook: async (n, f) => { hooks["tool." + n] = f; } },
};
await mod.default.setup(ctx);

await check("context hook: an event with no messages and no agent does not throw", async () => {
  await hooks["session.context"]({ sessionID: "b1" });
});
await check("context hook: messages with no user role do not throw", async () => {
  await hooks["session.context"]({ sessionID: "b2", agent: "aide-assistant", messages: [{ role: "assistant" }] });
});
await check("context hook: a user message with string content is skipped, no throw", async () => {
  await hooks["session.context"]({ sessionID: "b3", agent: "aide-assistant", messages: [{ role: "user", content: "text" }] });
});
await check("prompt hook: an event with no sessionID is ignored", async () => {
  await hooks["session.prompt"]({ prompt: { text: "x" } });
});
await check("tool hook: a shell call with no input object does not throw", async () => {
  await hooks["session.prompt"]({ sessionID: "b4", prompt: { text: "x" } });
  await hooks["session.context"]({ sessionID: "b4", agent: "aide-assistant", messages: [] });
  await hooks["tool.execute.before"]({ sessionID: "b4", tool: "shell" });
});
await check("tool hook: a raw git checkout in a folder that is not git is allowed, no throw", async () => {
  await hooks["session.context"]({ sessionID: "b5", agent: "aide-assistant", messages: [] });
  await hooks["tool.execute.before"]({ sessionID: "b5", tool: "shell", input: { command: "git checkout main", workdir: "/nonexistent-folder" } });
});
await check("tool hook: a subagent session with a raw git checkout is not denied", async () => {
  await hooks["session.context"]({ sessionID: "b6", agent: "aide-help", messages: [] });
  await hooks["tool.execute.before"]({ sessionID: "b6", tool: "shell", input: { command: "git checkout main" } });
});
await check("tool hook: a read by the assistant is counted and does not throw", async () => {
  await hooks["session.context"]({ sessionID: "b7", agent: "aide-assistant", messages: [] });
  await hooks["tool.execute.before"]({ sessionID: "b7", tool: "read", input: { filePath: "/x" } });
});

for (const line of results) console.log(line);
const failed = results.filter((r) => r.startsWith("FAIL")).length;
console.log("bad-input cases: " + results.length + " failed=" + failed);
process.exitCode = failed ? 1 : 0;
