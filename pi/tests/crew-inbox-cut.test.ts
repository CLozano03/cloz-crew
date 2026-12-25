import { test, mock } from "node:test";
import assert from "node:assert/strict";
import { mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import corte from "../extensions/corte.ts";
import crewInbox from "../extensions/crew-inbox.ts";

const flush = async () => { for (let i = 0; i < 20; i++) await new Promise((r) => setImmediate(r)); };
const tick = async () => { mock.timers.tick(4000); await flush(); };

function setup() {
	const dir = mkdtempSync(join(tmpdir(), "cut-inbox-"));
	for (const d of ["inbox", "panes"]) mkdirSync(join(dir, d));
	const log: string[] = []; // delivery order: "<session>:<worker>" and "summary requested"
	const summaryModel: string[] = [];
	const spawn = (id: string) => writeFileSync(join(dir, "panes", id), "p");
	const report = (id: string, status = "DONE") => writeFileSync(join(dir, "inbox", `${id}.md`), `STATUS: ${status}\n`);
	const gates: Record<string, Promise<void>> = {}; // holds finish.sh of one worker
	const model = { id: "claude-opus-5-6", missing: false };
	const ctx = {
		cwd: process.cwd(),
		get model() { return { provider: "anthropic", id: model.id }; },
		modelRegistry: { find: (provider: string, id: string) => (model.missing ? undefined : { provider, id }) },
		isIdle: () => true,
		getContextUsage: () => undefined,
		ui: { notify: () => {} },
	};
	const switches: string[] = []; // model.switched events: "<to> <trigger>"
	// One Pi session with both extensions, sharing one event bus as Pi does.
	const session = async (name: string) => {
		const on: Record<string, Function[]> = {};
		const bus: Record<string, Function[]> = {};
		let command: Function | undefined;
		const fire = async (e: string, ev: object = {}) => { for (const f of on[e] ?? []) await f(ev, ctx); };
		const pi = {
			on: (e: string, f: Function) => (on[e] ??= []).push(f),
			registerCommand: (n: string, o: { handler: Function }) => n === "corte" && (command = o.handler),
			events: {
				on: (c: string, f: Function) => ((bus[c] ??= []).push(f), () => void (bus[c] = bus[c].filter((g) => g !== f))),
				emit: (c: string, d: object) => bus[c]?.forEach((f) => f(d)),
			},
			exec: async (cmd: string, args: string[]) => {
				if (args[1]?.includes("CLOZ_DIR")) return { code: 0, stdout: dir };
				if (args[1] === "model.switched") switches.push(`${args[3].slice(3)} ${args[4].slice(8)}`);
				if (!args[0].endsWith("finish.sh")) return { code: 0, stdout: "" };
				const id = args[1];
				await gates[id];
				rmSync(join(dir, "panes", id), { force: true });
				return { code: 0, stdout: `report of ${id}\n${readFileSync(join(dir, "inbox", `${id}.md`), "utf8")}` };
			},
			sendMessage: (m: { content: string }) => log.push(`${name}:${/report of (\S+)/.exec(m.content)![1]}`),
			setModel: async (m: { id: string }) => ((model.id = m.id), true),
			sendUserMessage: (_m: string) => {
				log.push("summary requested");
				summaryModel.push(model.id);
				setImmediate(async () => { await summary(); await fire("agent_settled", { aborted: false }); });
			},
		};
		let summary = async () => {};
		// pi-background-tasks with nothing running.
		pi.events.on("pi-background-tasks:request:v1", (d: { request_id: string }) => pi.events.emit("pi-background-tasks:response:v1", { request_id: d.request_id, ok: true, result: { tasks: [] } }));
		corte(pi as never);
		crewInbox(pi as never);
		await fire("session_start");
		return {
			shutdown: () => fire("session_shutdown"),
			cut: async (opts: { during?: () => Promise<void>; cancel?: boolean; next?: () => Promise<unknown> }) => {
				const errors: string[] = [];
				summary = async () => { await opts.during?.(); writeFileSync(join(dir, "relevo.md"), "next step\n"); };
				await command!("", {
					...ctx,
					waitForIdle: async () => {},
					isIdle: () => false, // the summary turn is running
					ui: { notify: (m: string) => errors.push(m) },
					sessionManager: { getSessionFile: () => "/t/old.jsonl", getEntries: () => [] },
					newSession: async () => {
						if (opts.cancel) return { cancelled: true };
						await fire("session_shutdown");
						await opts.next?.();
						return { cancelled: false };
					},
				});
				return errors;
			},
		};
	};
	return { log, spawn, report, gates, session, model, switches, summaryModel };
}

async function withEnv(body: () => Promise<void>) {
	const env = { ...process.env };
	process.env.HERDR_ENV = "1";
	for (const k of ["CLOZ_WORKER", "CLOZ_ORCH_DIR", "HERDR_PANE_ID", "CLOZ_MODEL_SWITCH", "CLOZ_MODEL_THINK", "CLOZ_MODEL_ROUTINE"]) delete process.env[k];
	mock.timers.enable({ apis: ["setInterval"] });
	try {
		// corte resolves the state dir with the real lib.sh, which reads CLOZ_ORCH_DIR exported by crew-inbox
		await body();
	} finally {
		mock.timers.reset();
		process.env = env;
	}
}

test("cut: the report in hand is delivered first, later ones reach the new session once, old ones never again", () => withEnv(async () => {
	const t = setup();
	const old = await t.session("old");
	for (const id of ["a", "b"]) t.spawn(id);
	t.report("a");
	let release = () => {};
	t.gates.a = new Promise((r) => (release = r));
	await tick(); // finish.sh a is running
	t.report("b"); // arrives before the switch, while a is in hand
	t.spawn("c");
	setImmediate(release);
	let next: Awaited<ReturnType<typeof t.session>> | undefined;
	const errors = await old.cut({
		during: async () => { t.report("c"); await tick(); },
		next: async () => (next = await t.session("new")),
	});
	assert.deepEqual(errors, []);
	t.spawn("d");
	t.report("d"); // after the switch
	await tick();
	await tick();
	assert.deepEqual(t.log, ["old:a", "summary requested", "new:b", "new:c", "new:d"]);
	await next!.shutdown();
}));

test("cancelled cut: delivery resumes in the current session", () => withEnv(async () => {
	const t = setup();
	const s = await t.session("old");
	const errors = await s.cut({ cancel: true, during: async () => { t.spawn("a"); t.report("a"); await tick(); } });
	assert.match(errors[0], /cancelled/);
	await tick();
	await tick();
	assert.deepEqual(t.log, ["summary requested", "old:a"]);
	await s.shutdown();
}));

const [strong, cheap] = ["claude-opus-5-6", "claude-sonnet-5-6"];

test("cut after a routine DONE: the summary is written by the strong model and the switch is recorded", () => withEnv(async () => {
	const t = setup();
	const s = await t.session("old");
	for (const [id, status, want] of [["a", "FAIL", strong], ["b", "DONE", cheap]]) {
		t.spawn(id);
		t.report(id, status);
		await tick();
		assert.equal(t.model.id, want, status);
	}
	assert.deepEqual(await s.cut({ cancel: false }), []);
	assert.deepEqual(t.summaryModel, [strong]);
	assert.deepEqual(t.switches, [`${cheap} cloz-report`, `${strong} cloz-corte`]);
}));

test("cut leaves a model outside the pair, a switch turned off and a missing strong model alone", () => withEnv(async () => {
	for (const [id, env, missing] of [["other-model", undefined, false], [cheap, "0", false], [cheap, undefined, true]] as const) {
		if (env) process.env.CLOZ_MODEL_SWITCH = env;
		else delete process.env.CLOZ_MODEL_SWITCH;
		const t = setup();
		Object.assign(t.model, { id, missing });
		const s = await t.session("old");
		assert.deepEqual((await s.cut({})).filter((m) => !/not available/.test(m)), []);
		assert.deepEqual(t.summaryModel, [id]);
		assert.deepEqual(t.switches, []);
		await s.shutdown();
	}
}));
