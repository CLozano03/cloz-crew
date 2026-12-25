import { test, mock } from "node:test";
import assert from "node:assert/strict";
import { mkdirSync, mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import crewInbox from "../extensions/crew-inbox.ts";

const flush = async () => { for (let i = 0; i < 20; i++) await new Promise((r) => setImmediate(r)); };

test("queue: drained on start, after a worker ends and every 5 min; an empty queue runs nothing", async () => {
	const home = mkdtempSync(join(tmpdir(), "queue-"));
	const dir = join(home, "proj");
	for (const d of ["proj/inbox", "proj/panes", "queue"]) mkdirSync(join(home, d), { recursive: true });
	const saved = { ...process.env };
	Object.assign(process.env, { HERDR_ENV: "1", HERDR_PANE_ID: "one", CLOZ_HOME: home });
	delete process.env.CLOZ_WORKER;
	mock.timers.enable({ apis: ["setInterval", "Date"], now: 1_000_000 });
	try {
		const on: Record<string, Function> = {};
		let drains = 0;
		const sent: string[] = [];
		crewInbox({
			on: (e: string, f: Function) => (on[e] = f),
			registerCommand: () => {},
			events: { on: () => () => {} },
			exec: async (_cmd: string, args: string[]) => {
				if (args[1]?.includes("CLOZ_DIR")) return { code: 0, stdout: dir };
				if (args[0]?.endsWith("queue.sh")) {
					assert.deepEqual(args.slice(1), ["drain", "--auto"]);
					drains++;
					return { code: 0, stdout: "Queue: launched q1\n" };
				}
				return { code: 0, stdout: args[0]?.endsWith("finish.sh") ? "STATUS: DONE" : "" };
			},
			sendMessage: (m: { content: string }) => sent.push(m.content),
		} as never);
		await on.session_start({}, { cwd: dir, getContextUsage: () => undefined });
		const after = async (ms: number) => {
			for (let t = 0; t < ms; t += 4000) { mock.timers.tick(4000); await flush(); }
			return drains;
		};
		assert.equal(await after(400_000), 0, "empty queue");
		writeFileSync(join(home, "queue", "1-q1.json"), "{}");
		assert.equal(await after(4000), 1, "first look at a non-empty queue");
		assert.ok(sent.includes("Queue: launched q1"));
		assert.equal(await after(280_000), 1, "nothing ended yet");
		assert.equal(await after(20_000), 2, "5 minutes");
		writeFileSync(join(dir, "inbox", "w.md"), "STATUS: DONE\n");
		assert.equal(await after(8000), 3, "a worker ended");
		await on.session_shutdown();
		assert.equal(await after(600_000), 3, "closed session");
	} finally {
		mock.timers.reset();
		for (const k of Object.keys(process.env)) if (!(k in saved)) delete process.env[k];
		Object.assign(process.env, saved);
		rmSync(home, { recursive: true, force: true });
	}
});

test("queue: /corte does not wait for a drain; its line is pushed once reports resume", async () => {
	const home = mkdtempSync(join(tmpdir(), "queue-"));
	const dir = join(home, "proj");
	for (const d of ["proj/inbox", "proj/panes", "queue"]) mkdirSync(join(home, d), { recursive: true });
	writeFileSync(join(home, "queue", "1-q1.json"), "{}");
	const saved = { ...process.env };
	Object.assign(process.env, { HERDR_ENV: "1", HERDR_PANE_ID: "one", CLOZ_HOME: home });
	delete process.env.CLOZ_WORKER;
	mock.timers.enable({ apis: ["setInterval", "Date"], now: 1_000_000 });
	try {
		const on: Record<string, Function> = {};
		let reports!: (d: unknown) => void;
		let drained!: (r: unknown) => void;
		const sent: string[] = [];
		crewInbox({
			on: (e: string, f: Function) => (on[e] = f),
			registerCommand: () => {},
			events: { on: (c: string, f: (d: unknown) => void) => (c === "cloz:reports" && (reports = f), () => {}) },
			exec: (_cmd: string, args: string[]) => {
				if (args[0]?.endsWith("queue.sh")) return new Promise((r) => (drained = r));
				return Promise.resolve({ code: 0, stdout: args[1]?.includes("CLOZ_DIR") ? dir : "" });
			},
			sendMessage: (m: { content: string }) => sent.push(m.content),
		} as never);
		await on.session_start({}, { cwd: dir, getContextUsage: () => undefined });
		const tick = async () => { mock.timers.tick(4000); await flush(); };
		await tick();
		const cut: { paused: boolean; idle?: Promise<void> } = { paused: true };
		reports(cut);
		let idle = false;
		void cut.idle!.then(() => (idle = true));
		await flush();
		assert.equal(idle, true, "idle while the drain still runs");
		drained({ code: 0, stdout: "Queue: launched q1\n" });
		await flush();
		assert.deepEqual(sent, [], "nothing pushed into the cut");
		reports({ paused: false });
		await tick();
		assert.deepEqual(sent, ["Queue: launched q1"]);
		await on.session_shutdown();
	} finally {
		mock.timers.reset();
		for (const k of Object.keys(process.env)) if (!(k in saved)) delete process.env[k];
		Object.assign(process.env, saved);
		rmSync(home, { recursive: true, force: true });
	}
});
