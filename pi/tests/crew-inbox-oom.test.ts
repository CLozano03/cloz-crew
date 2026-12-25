import { test, mock } from "node:test";
import assert from "node:assert/strict";
import { mkdirSync, mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import crewInbox from "../extensions/crew-inbox.ts";

const flush = async () => { for (let i = 0; i < 20; i++) await new Promise((r) => setImmediate(r)); };

test("an OOM kill in a worker's scope is told to the orchestrator once", async () => {
	const dir = mkdtempSync(join(tmpdir(), "oom-"));
	for (const d of ["inbox", "panes", "cgroup"]) mkdirSync(join(dir, d));
	const saved = { ...process.env };
	Object.assign(process.env, { HERDR_ENV: "1", HOME: dir });
	delete process.env.CLOZ_WORKER;
	delete process.env.HERDR_PANE_ID;
	mock.timers.enable({ apis: ["setInterval"] });
	try {
		const on: Record<string, Function> = {};
		const sent: string[] = [];
		crewInbox({
			on: (e: string, f: Function) => (on[e] = f),
			registerCommand: () => {},
			events: { on: () => () => {} },
			exec: async (_cmd: string, args: string[]) => ({ code: 0, stdout: args[1]?.includes("CLOZ_DIR") ? dir : args[1] === "--orphans" ? "" : '"agent_status":"working"' }),
			sendMessage: (m: { content: string }) => sent.push(m.content),
		} as never);
		await on.session_start({}, { cwd: dir, getContextUsage: () => undefined });
		const events = join(dir, "memory.events");
		writeFileSync(join(dir, "panes", "01-a"), "p1");
		writeFileSync(join(dir, "cgroup", "01-a"), events + "\n");
		const scans = async () => { for (let i = 0; i < 6; i++) { mock.timers.tick(4000); await flush(); } };
		writeFileSync(events, "oom 0\noom_kill 0\n");
		await scans();
		assert.equal(sent.length, 0);
		writeFileSync(events, "oom 1\noom_kill 2\n");
		await scans();
		assert.equal(sent.length, 1);
		assert.match(sent[0], /01-a hit its memory cap.*killed 2/);
		await on.session_shutdown();
	} finally {
		mock.timers.reset();
		for (const k of Object.keys(process.env)) if (!(k in saved)) delete process.env[k];
		Object.assign(process.env, saved);
		rmSync(dir, { recursive: true, force: true });
	}
});
