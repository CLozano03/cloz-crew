import { test } from "node:test";
import assert from "node:assert/strict";
import crewInbox from "../extensions/crew-inbox.ts";

// The extension through its public seams: the input event and /model-switch, against a fake pi.
function setup(env: Record<string, string> = {}, opts: { model?: string; missing?: boolean; noAuth?: boolean; throws?: boolean } = {}) {
	const saved = { ...process.env };
	for (const k of ["CLOZ_WORKER", "CLOZ_MODEL_SWITCH", "CLOZ_MODEL_THINK", "CLOZ_MODEL_ROUTINE"]) delete process.env[k];
	Object.assign(process.env, { HERDR_ENV: "1", ...env });
	const on: Record<string, Function> = {};
	const commands: Record<string, Function> = {};
	const events: string[][] = [];
	const notes: string[] = [];
	const ctx = {
		cwd: "/nowhere",
		model: { provider: "anthropic", id: opts.model ?? "claude-sonnet-5-6" },
		isIdle: () => true,
		modelRegistry: { find: (provider: string, id: string) => (opts.missing ? undefined : { provider, id }) },
		ui: { notify: (m: string) => notes.push(m) },
	};
	crewInbox({
		on: (e: string, f: Function) => (on[e] = f),
		registerCommand: (n: string, o: { handler: Function }) => (commands[n] = o.handler),
		events: { on: () => () => {} },
		setModel: async (m: typeof ctx.model) => {
			if (opts.throws) throw new Error("No API key");
			return opts.noAuth ? false : ((ctx.model = m), true);
		},
		exec: async (_c: string, args: string[]) => (events.push(args), { code: 0, stdout: "" }),
	} as never);
	process.env = saved;
	const say = () => on.input?.({ source: "interactive", text: "secret words" }, ctx);
	return { ctx, on, commands, events, notes, say };
}

test("on by default: a human message runs on claude-opus-5-6 and the switch is logged without its text", async () => {
	const t = setup();
	await t.say();
	assert.equal(t.ctx.model.id, "claude-opus-5-6");
	assert.equal(t.events.length, 1);
	const [script, ...args] = t.events[0];
	assert.match(script, /emit\.sh$/);
	assert.deepEqual(args, ["model.switched", "from=claude-sonnet-5-6", "to=claude-opus-5-6", "trigger=human"]);
});

test("CLOZ_MODEL_SWITCH=0 and /model-switch off turn it off", async () => {
	const env = setup({ CLOZ_MODEL_SWITCH: "0" });
	await env.say();
	const cmd = setup();
	await cmd.commands["model-switch"]("off", cmd.ctx);
	await cmd.say();
	for (const t of [env, cmd]) assert.equal(t.ctx.model.id, "claude-sonnet-5-6");
});

test("the variables change the pair", async () => {
	const t = setup({ CLOZ_MODEL_THINK: "big", CLOZ_MODEL_ROUTINE: "small" }, { model: "small" });
	await t.say();
	assert.equal(t.ctx.model.id, "big");
});

test("workers are never affected", () => assert.deepEqual(setup({ CLOZ_WORKER: "1" }).on, {}));

test("wanted model unavailable: keeps the model and says so once", async () => {
	for (const opts of [{ missing: true }, { noAuth: true }, { throws: true }]) {
		const t = setup({}, opts);
		await t.say();
		await t.say();
		assert.equal(t.ctx.model.id, "claude-sonnet-5-6");
		assert.equal(t.notes.length, 1);
		assert.match(t.notes[0], /claude-opus-5-6/);
		assert.equal(t.events.length, 0);
	}
});
