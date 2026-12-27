// Fake-ctx test for aide-workflow-hook: the pure rules, with real temporary git checkouts. No model. Run: node test.mjs
// This is not the proof of the hook: the proof is a real OpenCode run (see README).
import assert from "node:assert/strict";
import { mkdtempSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import { execFileSync } from "node:child_process";
import * as mod from "./index.js";

const git = (dir, ...args) => execFileSync("git", ["-C", dir, ...args], { stdio: "pipe" }).toString();

// Temporary main checkout (branch main) and a linked worktree of it on another branch.
const base = mkdtempSync(join(tmpdir(), "workflow-hook-"));
const main = join(base, "main-checkout");
const wt = join(base, "linked");
execFileSync("git", ["init", "-q", "-b", "main", main]);
git(main, "-c", "user.name=t", "-c", "user.email=t@t", "commit", "-q", "--allow-empty", "-m", "init");
git(main, "worktree", "add", "-q", "-b", "task/x", wt);

// Gitinfo: main checkout is main; linked worktree is not, even on its own branch.
const mi = await mod.gitInfo(main);
assert.equal(mi.isMain, true);
assert.equal(mi.branch, "main");
const wi = await mod.gitInfo(wt);
assert.equal(wi.isMain, false);
assert.notEqual(wi.gitDir, wi.commonDir);

// Raw git in the main checkout is denied; the same command in the linked worktree is allowed.
const st = { lastUser: "do it", reads: 1 };
assert.match(await mod.bashDenial("git checkout main", main, st), /step 2000/);
assert.match(await mod.bashDenial("git branch -d task/x", main, st), /step 2000/);
assert.match(await mod.bashDenial("git worktree remove ../x", main, st), /step 2000/);
assert.equal(await mod.bashDenial("git checkout main", wt, st), "");
// A cd into the linked worktree changes the folder the command works in.
assert.equal(await mod.bashDenial("cd " + wt + " && git checkout task/x", main, st), "");
assert.match(await mod.bashDenial("cd " + main + " && git switch main", wt, st), /step 2000/);

// Dispatch with --model: denied unless the last user message says model.
const dispatch = "python3 -I run_job.py dispatch --agent a --skill s --type t --difficulty 1 --title T --steps f --model m";
assert.match(await mod.bashDenial(dispatch, main, st), /step 3/);
assert.equal(await mod.bashDenial(dispatch, main, { lastUser: "use model Haiku", reads: 1 }), "");
assert.equal(await mod.bashDenial(dispatch.replace(" --model m", ""), main, st), "");

// Dispatch output through head, cut or grep: denied.
assert.match(await mod.bashDenial("python3 run_job.py dispatch --job 1 --steps f | head -5", main, st), /step 3/);
assert.match(await mod.bashDenial("python3 run_job.py dispatch --job 1 --steps f | grep x", main, st), /step 3/);

// Gate pass, judge, close: denied with no read in the session; allowed after one.
const gate = "python3 -I run_job.py step_gate 220 pass";
assert.match(await mod.bashDenial(gate, main, { lastUser: "", reads: 0 }), /step 4/);
assert.equal(await mod.bashDenial(gate, main, { lastUser: "", reads: 2 }), "");
assert.match(await mod.bashDenial("python3 -I run_job.py close 220", main, { lastUser: "", reads: 0 }), /step 4/);

// Merge: denied unless the user's last message says merge.
assert.match(await mod.bashDenial("sh commit.sh task merge", main, { lastUser: "ok", reads: 1 }), /step 6/);
assert.equal(await mod.bashDenial("sh commit.sh task merge", main, { lastUser: "Please merge it", reads: 1 }), "");

// Ordinary commands are not denied.
assert.equal(await mod.bashDenial("git status", main, st), "");
assert.equal(await mod.bashDenial("sh commit.sh status", main, st), "");

// Session map stays bounded and keeps the newest.
const m = new Map();
for (let i = 0; i < mod.MAX_SESSIONS + 5; i++) mod.remember(m, "s" + i, { i });
assert.equal(m.size, mod.MAX_SESSIONS);
assert.equal(m.has("s0"), false);

// Prompt text is read from the prompt event.
assert.equal(mod.promptText({ prompt: { text: "hello" } }), "hello");
assert.equal(mod.promptText({}), "");

// The context block: the workflow, the open jobs and the first line; only the assistant agent gets it.
assert.equal(mod.isAssistant("aide-assistant"), true);
assert.equal(mod.isAssistant("aide-help"), false);
const block = await mod.contextBlock();
assert.match(block, /Workflow of aide-assistant/);
assert.match(block, /Open jobs/);
assert.match(block, /Restate the request, then run the workflow step by step\.$/);

// The hook's setup with a fake ctx: a subagent session gets no context; an assistant session does.
const hooks = {};
const ctx = {
  location: { directory: main },
  session: { hook: async (name, fn) => { hooks["session." + name] = fn; } },
  tool: { hook: async (name, fn) => { hooks["tool." + name] = fn; } },
};
await mod.default.setup(ctx);
const userMsg = () => ({ id: "u", role: "user", content: [{ type: "text", text: "hi" }] });
const ev = { sessionID: "s1", agent: "aide-help", messages: [userMsg()] };
await hooks["session.context"](ev);
assert.equal(ev.messages[0].content.length, 1, "subagent: no block added");
const ev2 = { sessionID: "s2", agent: "aide-assistant", messages: [userMsg()] };
await hooks["session.context"](ev2);
assert.equal(ev2.messages[0].content.length, 2, "assistant: block added to the last user message");
assert.match(ev2.messages[0].content[1].text, /Workflow of aide-assistant/);
assert.match(ev2.messages[0].content[1].text, /Restate the request, then run the workflow step by step\.$/);
// A context call with no messages field does not crash.
await hooks["session.context"]({ sessionID: "s3", agent: "aide-assistant" });

// The tool hook throws the denial for a raw checkout in the main checkout, and not for an allowed command.
await hooks["session.prompt"]({ sessionID: "s2", prompt: { text: "go" } });
await assert.rejects(
  hooks["tool.execute.before"]({ sessionID: "s2", tool: "bash", input: { command: "git checkout main", workdir: main } }),
  /step 2000/,
);
await hooks["tool.execute.before"]({ sessionID: "s2", tool: "bash", input: { command: "git status", workdir: main } });
// A subagent session is never denied.
await hooks["tool.execute.before"]({ sessionID: "s1", tool: "bash", input: { command: "git checkout main", workdir: main } });

// The real-run proof script parses as POSIX sh (the run itself needs a model; see README).
execFileSync("sh", ["-n", join(dirname(fileURLToPath(import.meta.url)), "proof.sh")]);

writeFileSync(join(base, "done.txt"), "ok");
console.log("PASS aide-workflow-hook pure rules: " + base);
