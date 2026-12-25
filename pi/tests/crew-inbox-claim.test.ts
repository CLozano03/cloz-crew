import { test, mock } from "node:test";
import assert from "node:assert/strict";
import { mkdirSync, mkdtempSync, rmSync, utimesSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import crewInbox from "../extensions/crew-inbox.ts";

const flush = async () => { for (let i = 0; i < 20; i++) await new Promise((r) => setImmediate(r)); };

/** State dir of one project; run(pane) = one orchestrator session in that pane, returning the workers it handed to finish.sh. */
async function project(body: (p: { run: (pane: string) => Promise<string[]>; spawn: (owner?: string) => void; report: () => void }) => Promise<void>) {
	const dir = mkdtempSync(join(tmpdir(), "claim-"));
	for (const d of ["inbox", "panes", "orchs"]) mkdirSync(join(dir, d));
	const saved = { ...process.env };
	process.env.HERDR_ENV = "1";
	delete process.env.CLOZ_WORKER;
	mock.timers.enable({ apis: ["setInterval"] });
	let clock = 1000; // distinct mtimes without sleeping
	const write = (file: string, text: string) => {
		writeFileSync(join(dir, file), text);
		utimesSync(join(dir, file), ++clock, clock);
	};
	try {
		await body({
			spawn: (owner) => {
				write("panes/a", "p");
				if (owner !== undefined) write("orchs/a", `${owner}\n`);
			},
			report: () => write("inbox/a.md", "STATUS: DONE\n"),
			run: async (pane) => {
				process.env.HERDR_PANE_ID = pane;
				const on: Record<string, Function> = {};
				const got: string[] = [];
				crewInbox({
					on: (e: string, f: Function) => (on[e] = f),
					registerCommand: () => {},
					events: { on: () => () => {} },
					exec: async (_cmd: string, args: string[]) => {
						if (args[1]?.includes("CLOZ_DIR")) return { code: 0, stdout: dir };
						if (args[1] === "--orphans") return { code: 0, stdout: "" }; // the sweep at start: nothing left behind
						if (args[0]?.endsWith("finish.sh")) got.push(args.slice(1).join(" "));
						return { code: args[0] === "agent" ? 1 : 0, stdout: "" }; // herdr knows no worker
					},
					sendMessage: () => {},
				} as never);
				await on.session_start({}, { cwd: dir });
				mock.timers.tick(4000);
				await flush();
				await on.session_shutdown();
				return got;
			},
		});
	} finally {
		mock.timers.reset();
		for (const k of Object.keys(process.env)) if (!(k in saved)) delete process.env[k];
		Object.assign(process.env, saved);
		rmSync(dir, { recursive: true, force: true });
	}
}

test("ownerless report: only the first session takes it, also later and after its reload", () => project(async (p) => {
	p.spawn("");
	p.report();
	assert.deepEqual(await p.run("one"), ["a"]);
	assert.deepEqual(await p.run("two"), []);
	assert.deepEqual(await p.run("one"), ["a"]);
	p.report(); // a new version
	assert.deepEqual(await p.run("two"), []);
}));

test("ownerless dead pane: only the first session takes it", () => project(async (p) => {
	p.spawn("");
	assert.deepEqual(await p.run("one"), ["--dead a"]); // 1970 mtimes: past the spawn grace
	assert.deepEqual(await p.run("two"), []);
}));

test("owned report: its pane only", () => project(async (p) => {
	p.spawn("one");
	p.report();
	assert.deepEqual(await p.run("two"), []);
	assert.deepEqual(await p.run("one"), ["a"]);
}));

test("legacy report: every session", () => project(async (p) => {
	p.spawn();
	p.report();
	assert.deepEqual(await p.run("one"), ["a"]);
	assert.deepEqual(await p.run("two"), ["a"]);
}));

test("respawn of the same id: the old claim does not hold", () => project(async (p) => {
	p.spawn("");
	p.report();
	assert.deepEqual(await p.run("one"), ["a"]);
	p.spawn("");
	p.report();
	assert.deepEqual(await p.run("two"), ["a"]);
}));
