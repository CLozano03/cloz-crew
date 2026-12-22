import { test } from "node:test";
import assert from "node:assert/strict";
import { mkdtempSync, symlinkSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import corte from "../extensions/corte.ts";
import guard from "../extensions/guard.ts";
import { kickoffPrompt, relayPrompt, summaryError } from "../lib/corte.ts";

test("summary request: handoff skill, fixed file, 40 lines, only next step and unfiled context", () => {
	const r = relayPrompt("/s/relevo.md", "/k/cloz-handoff/SKILL.md");
	for (const w of [/\/k\/cloz-handoff\/SKILL\.md/, /\/s\/relevo\.md/, /40 lines/, /next step/, /stored in no file/]) assert.match(r, w);
});

test("summary is rejected when missing, empty, old or too long", () => {
	const at = 1000;
	assert.match(summaryError(undefined, at)!, /not written/);
	assert.match(summaryError({ mtimeMs: at, text: " \n" }, at)!, /empty/);
	assert.match(summaryError({ mtimeMs: at - 1, text: "x" }, at)!, /older/);
	assert.match(summaryError({ mtimeMs: at, text: "x\n".repeat(41) }, at)!, /41 lines/);
	assert.equal(summaryError({ mtimeMs: at, text: "x\n".repeat(40) }, at), undefined);
});

test("first message of the new session", () => {
	const k = kickoffPrompt("/s/relevo.md", "/s/prefs.md", "/t/old.jsonl");
	for (const w of ["/s/relevo.md", "cloz-status", "cloz-decide list", "/s/prefs.md", "/t/old.jsonl"]) assert.ok(k.includes(w), w);
	assert.match(k, /only for a specific missing fact/);
	assert.match(k, /next step.*human decision/s);
});

// Fake pi: runs /corte against a temporary state dir; `agent` is what the model does with the summary request.
async function cut({ tasks = [] as object[], answer = true, agent = (_file: string) => {}, worker = false } = {}) {
	const home = mkdtempSync(join(tmpdir(), "corte-"));
	const log = { asked: [] as string[], sent: [] as string[], errors: [] as string[], kickoff: "", parent: "" };
	const on: Record<string, Function> = {};
	const bus: Record<string, Function> = {};
	let command: Function | undefined;
	const env = { ...process.env };
	process.env.CLOZ_ORCH_DIR = home;
	if (worker) process.env.CLOZ_WORKER = "1";
	else delete process.env.CLOZ_WORKER;
	corte({
		on: (e: string, f: Function) => (on[e] = f),
		registerCommand: (_n: string, o: { handler: Function }) => (command = o.handler),
		events: {
			on: (c: string, f: Function) => ((bus[c] = f), () => {}),
			emit: (_c: string, req: { request_id: string }) => bus["pi-background-tasks:response:v1"]?.({ request_id: req.request_id, ok: true, result: { tasks } }),
		},
		sendUserMessage: (m: string) => {
			log.sent.push(m);
			setImmediate(() => { agent(join(home, "relevo.md")); on.agent_settled({ aborted: false }); });
		},
	} as never);
	try {
		await command?.("", {
			cwd: process.cwd(),
			waitForIdle: async () => {},
			ui: { confirm: async (_t: string, m: string) => (log.asked.push(m), answer), notify: (m: string, t: string) => t === "error" && log.errors.push(m) },
			sessionManager: { getSessionFile: () => "/t/old.jsonl", getEntries: () => [] },
			newSession: async (o: { parentSession: string; withSession: Function }) => {
				log.parent = o.parentSession;
				await o.withSession({ sendUserMessage: async (m: string) => (log.kickoff = m) });
				return { cancelled: false };
			},
		});
	} finally {
		process.env = env;
	}
	return { ...log, command };
}
const writes = (f: string) => writeFileSync(f, "next: merge 01\n");

test("a written summary opens a child session that starts from it", async () => {
	const r = await cut({ agent: writes });
	assert.deepEqual(r.asked, []);
	assert.equal(r.parent, "/t/old.jsonl");
	assert.ok(r.kickoff.includes("relevo.md") && r.kickoff.includes("/t/old.jsonl"));
});
test("no summary: no session change and a visible reason", async () => {
	const r = await cut();
	assert.equal(r.parent, "");
	assert.match(r.errors[0], /not written/);
});
test("running tasks are listed; 'no' cancels before the summary request", async () => {
	const tasks = [{ status: "running", command: "npm run dev" }, { status: "completed", command: "ls" }];
	const r = await cut({ tasks, answer: false });
	assert.ok(r.asked[0].includes("npm run dev") && !r.asked[0].includes("ls"));
	assert.deepEqual(r.sent, []);
	assert.equal((await cut({ tasks, agent: writes })).parent, "/t/old.jsonl");
});
test("workers get no command", async () => assert.equal((await cut({ worker: true })).command, undefined));

test("read is refused on the previous transcript only", async () => {
	const dir = mkdtempSync(join(tmpdir(), "corte-"));
	const old = join(dir, "old.jsonl");
	writeFileSync(old, "{}");
	symlinkSync(old, join(dir, "link.jsonl"));
	const on: Record<string, Function> = {};
	delete process.env.CLOZ_WORKER; // the suite may run inside a cloz worker
	guard({ on: (e: string, f: Function) => (on[e] = f), events: { emit() {} } } as never);
	const ctx = { cwd: dir, sessionManager: { getHeader: () => ({ parentSession: old }) } };
	const read = (path: string) => on.tool_call({ toolName: "read", input: { path } }, ctx);
	for (const p of [old, "old.jsonl", "link.jsonl"]) assert.match((await read(p)).reason, /rg -m/, p);
	assert.equal(await read("other.md"), undefined);
});
