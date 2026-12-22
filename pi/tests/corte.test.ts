import { test, type TestContext } from "node:test";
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

// Fake pi: runs /corte against a temporary state dir; `agent` is what the model does with the summary request (null: the turn never starts).
// `list` answers each task listing (undefined: no answer); `reports` is the report in hand.
type Reply = { ok: boolean; error?: string; result?: { tasks: object[] } } | undefined;
const running = (...commands: string[]): Reply => ({ ok: true, result: { tasks: commands.map((command) => ({ id: command, status: "running", command })) } });
async function cut({ tasks = [] as object[], answer = true as boolean | boolean[], agent = ((_file: string) => {}) as ((file: string) => void) | null, worker = false, list = undefined as undefined | (() => Reply), reports = undefined as Promise<void> | undefined, twice = false, again = false, stuck = 0, onIdle = () => {} } = {}) {
	const home = mkdtempSync(join(tmpdir(), "corte-"));
	const log = { asked: [] as string[], sent: [] as string[], errors: [] as string[], notices: [] as string[], paused: [] as boolean[], kickoff: "", parent: "" };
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
			emit: (c: string, data: { request_id: string; paused: boolean; idle?: Promise<void> }) => {
				if (c === "cloz:reports") {
					log.paused.push(data.paused);
					data.idle = reports;
					return;
				}
				const reply = list ? list() : { ok: true, result: { tasks } };
				if (reply) bus["pi-background-tasks:response:v1"]?.({ request_id: data.request_id, ...reply });
			},
		},
		sendUserMessage: (m: string) => {
			log.sent.push(m);
			if (agent && log.sent.length > stuck) setImmediate(() => { agent(join(home, "relevo.md")); on.agent_settled({ aborted: false }); });
		},
	} as never);
	const ctx = {
		cwd: process.cwd(),
		waitForIdle: async () => onIdle(),
		isIdle: () => true,
		ui: {
			confirm: async (title: string, m: string) => (log.asked.push(`${title}\n${m}`), Array.isArray(answer) ? answer.shift()! : answer),
			notify: (m: string, t: string) => (t === "error" ? log.errors : log.notices).push(m),
		},
		sessionManager: { getSessionFile: () => "/t/old.jsonl", getEntries: () => [] },
		newSession: async (o: { parentSession: string; withSession: Function }) => {
			log.parent = o.parentSession;
			await o.withSession({ sendUserMessage: async (m: string) => (log.kickoff = m) });
			return { cancelled: false };
		},
	};
	try {
		const first = command?.("", ctx);
		if (twice) await command?.("", ctx);
		await first;
		if (again) await command?.("", ctx);
	} finally {
		process.env = env;
	}
	return { ...log, command };
}
// Runs a cut on a mocked clock, so its timeouts elapse at once.
async function onFakeClock(t: TestContext, options: Parameters<typeof cut>[0]) {
	t.mock.timers.enable({ apis: ["setTimeout", "setInterval"] });
	let done = false;
	const result = cut(options).finally(() => (done = true));
	for (let i = 0; i < 300 && !done; i++) {
		await new Promise(setImmediate);
		t.mock.timers.tick(1000);
	}
	assert.ok(done, "/corte never ended");
	return result;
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
	const tasks = [{ id: "1", status: "running", command: "npm run dev" }, { id: "2", status: "completed", command: "sleep 9" }];
	const r = await cut({ tasks, answer: false });
	assert.ok(r.asked[0].includes("npm run dev") && !r.asked[0].includes("sleep 9"));
	assert.deepEqual(r.sent, []);
	assert.equal((await cut({ tasks, agent: writes })).parent, "/t/old.jsonl");
});
test("tasks are listed once the session is idle", async () => {
	let idle = false;
	const r = await cut({ onIdle: () => (idle = true), list: () => (idle ? running("late") : running()), answer: false });
	assert.match(r.asked[0], /late/);
	assert.deepEqual(r.sent, []);
});
test("a task started during the summary turn is asked about; 'no' keeps the session and resumes reports", async () => {
	let summarized = false;
	const list = () => (summarized ? running("old", "new") : running("old"));
	const agent = (f: string) => ((summarized = true), writes(f));
	const r = await cut({ list, answer: [true, false], agent });
	assert.ok(r.asked[1].includes("new") && !r.asked[1].includes("old"));
	assert.equal(r.parent, "");
	assert.deepEqual(r.paused, [true, false]);
	summarized = false;
	assert.equal((await cut({ list, agent })).parent, "/t/old.jsonl");
});
test("confirmed tasks are not asked about twice", async () => assert.equal((await cut({ list: () => running("dev"), agent: writes })).asked.length, 1));
test("a task started while a question is open is asked about before going on", async () => {
	let calls = 0;
	let idles = 0;
	const list = () => (++calls === 1 ? running("old") : running("old", "new"));
	const r = await cut({ list, answer: [true, false], agent: writes, onIdle: () => idles++ });
	assert.ok(r.asked[1].includes("new") && !r.asked[1].includes("old"));
	assert.equal(idles, 2); // once before each listing
	assert.deepEqual(r.sent, []);
});
test("a blind 'yes' is asked once per point, and a list that comes back is checked", async () => {
	const down = { ok: false, error: "boom" };
	assert.equal((await cut({ list: () => down, agent: writes })).asked.length, 2); // before the summary, before the switch
	let calls = 0;
	const r = await cut({ list: () => (++calls === 1 ? down : running("late")), answer: [true, false], agent: writes });
	assert.match(r.asked[1], /late/);
	assert.deepEqual(r.sent, []);
});
test("a task list that errors is not taken as empty", async () => {
	const list = () => ({ ok: false, error: "boom" });
	const r = await cut({ list, answer: false, agent: writes });
	assert.match(r.asked[0], /Cannot list background tasks[\s\S]*boom/);
	assert.deepEqual(r.sent, []);
	assert.equal((await cut({ list, agent: writes })).parent, "/t/old.jsonl");
});
test("an unanswered task list is not taken as empty", async (t) => {
	const r = await onFakeClock(t, { list: () => undefined, answer: false });
	assert.match(r.asked[0], /Cannot list background tasks/);
	assert.deepEqual(r.sent, []);
});
test("a summary turn that never starts ends in a visible error", async (t) => {
	const r = await onFakeClock(t, { agent: null });
	assert.match(r.errors[0], /never started/);
	assert.equal(r.parent, "");
	assert.deepEqual(r.paused, [true, false]);
});
test("/corte works again after a summary turn that never started", async (t) => {
	const r = await onFakeClock(t, { agent: writes, stuck: 1, again: true });
	assert.match(r.errors[0], /never started/);
	assert.equal(r.parent, "/t/old.jsonl");
});
test("a second /corte says one is running", async () => {
	const r = await cut({ agent: writes, twice: true });
	assert.match(r.notices[0], /already running/);
	assert.equal(r.sent.length, 1);
});
test("waiting for a report in progress is announced, an instant one is not", async (t) => {
	assert.deepEqual((await cut({ agent: writes, reports: Promise.resolve() })).notices, []);
	const r = await onFakeClock(t, { agent: writes, reports: new Promise((done) => setImmediate(() => setImmediate(() => setImmediate(done)))) });
	assert.match(r.notices[0], /waiting for the report/);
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
