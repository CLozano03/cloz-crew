import { test } from "node:test";
import assert from "node:assert/strict";
import delegateNotice from "../extensions/delegate-notice.ts";
import { type Call, fresh, humanWrote, isDelegation, type Limits, step, text } from "../lib/delegate-notice.ts";

const L: Limits = { calls: 20, context: 80_000 };
const read: Call = { tool: "read" };
const sh = (command: string, failed = false, output = ""): Call => ({ tool: "bash", command, failed, output });

function run(calls: Call[], opts: { tokens?: number | null; limits?: Limits; state?: ReturnType<typeof fresh> } = {}) {
	let state = opts.state ?? fresh();
	const notices: { reason: string; n: number }[] = [];
	const done: { reason: string; n: number; delegated: boolean }[] = [];
	for (const c of calls) {
		const r = step(state, c, opts.tokens, opts.limits ?? L);
		state = r.state;
		notices.push(...r.notices);
		done.push(...r.done);
	}
	return { state, notices, done };
}
const times = (n: number, c: Call = read) => Array<Call>(n).fill(c);

test("notice on the 20th own call, once per run", () => {
	assert.equal(run(times(19)).notices.length, 0);
	assert.deepEqual(run(times(60)).notices, [{ reason: "streak", n: 20 }]);
});

test("cloz commands, forms and other tools do not count", () => {
	const skip = [sh("cloz-status"), sh("cd /x && cloz-decide list"), sh("bash /h/cloz-crew/scripts/finish.sh a"), { tool: "ask_user_question" }, { tool: "bg_status" }];
	assert.equal(run([...times(19), ...skip]).notices.length, 0);
	assert.equal(run([...times(19), sh("grep cloz-spawn x")]).notices.length, 1);
});

test("delegating or the human writing restarts the run", () => {
	for (const d of [sh("cloz-spawn implement tdd a t.md"), sh("cd /r && cloz-spawn x", true, "Command exited with code 4")]) {
		assert.equal(run([...times(19), d, ...times(19)]).notices.length, 0, JSON.stringify(d));
		assert.equal(run([...times(20), d, ...times(20)]).notices.length, 2);
	}
	assert.equal(run([...times(19), sh("cloz-spawn x", true, "Command exited with code 1"), read]).notices.length, 1);
	assert.equal(run(times(20), { state: humanWrote(run(times(20)).state) }).notices.length, 1);
});

test("context: once per crossing, rearms below the limit, unknown never triggers", () => {
	const cloz = [sh("cloz-status")];
	const a = run(times(3, cloz[0]), { tokens: 81_000 });
	assert.deepEqual(a.notices, [{ reason: "context", n: 81_000 }]);
	const unknown = run(cloz, { tokens: null, state: humanWrote(a.state) });
	assert.equal(run(cloz, { tokens: 90_000, state: unknown.state }).notices.length, 0);
	const low = run(cloz, { tokens: 1000, state: a.state });
	assert.equal(run(cloz, { tokens: 80_000, state: low.state }).notices.length, 1);
	assert.equal(run(cloz, { tokens: undefined }).notices.length, 0);
});

test("0 turns a limit off", () => assert.equal(run(times(40), { tokens: 99_000, limits: { calls: 0, context: 0 } }).notices.length, 0));

test("outcome: delegation within the next 5 calls", () => {
	assert.deepEqual(run([...times(24), sh("cloz-spawn implement tdd a t.md")]).done, [{ reason: "streak", n: 20, delegated: true }]);
	assert.deepEqual(run([...times(25), sh("cloz-spawn implement tdd a t.md")]).done, [{ reason: "streak", n: 20, delegated: false }]);
});

test("text: one line; finish the current task, delegate only a separate block", () => {
	const t = text([{ reason: "streak", n: 20 }, { reason: "context", n: 81_234 }]);
	assert.equal(t.split("\n").length, 1);
	assert.match(t, /20 own tool calls.*81234.*finish it yourself.*separate block.*cloz-spawn.*\/corte/);
	assert.doesNotMatch(text([{ reason: "streak", n: 20 }]), /\/corte/); // only with the context notice
});

function setup(env: Record<string, string> = {}) {
	const saved = { ...process.env };
	for (const k of ["CLOZ_WORKER", "CLOZ_DELEGATE_AFTER", "CLOZ_DELEGATE_CONTEXT"]) delete process.env[k];
	Object.assign(process.env, { CLOZ_DELEGATE_AFTER: "2", CLOZ_DELEGATE_CONTEXT: "0", ...env });
	const on: Record<string, Function> = {};
	const sent: any[][] = [];
	const logged: string[][] = [];
	delegateNotice({
		on: (e: string, f: Function) => (on[e] = f),
		sendMessage: (...a: any[]) => sent.push(a),
		exec: async (_c: string, a: string[]) => (logged.push(a.slice(1)), { code: 0, stdout: "" }),
	} as never);
	process.env = saved;
	const ctx = { cwd: "/nowhere", getContextUsage: () => ({ tokens: 5 }), sessionManager: { getEntries: () => [] } };
	const call = () => on.tool_result?.({ toolName: "read", input: {}, isError: false, content: [] }, ctx);
	return { on, sent, logged, ctx, call };
}

test("only an orchestrator sees it: a steer that starts no turn, logged with its outcome", async () => {
	const t = setup();
	await t.call();
	await t.call();
	assert.equal(t.sent.length, 0);
	await t.on.input({ source: "interactive", text: "/skill:cloz-orchestrate go" }, t.ctx);
	await t.call();
	await t.call();
	assert.equal(t.sent.length, 1);
	assert.deepEqual(t.sent[0][1], { deliverAs: "steer" });
	await t.on.session_shutdown({}, t.ctx);
	assert.deepEqual(t.logged, [["delegate.notice", "reason=streak", "n=2", "delegated=0"]]);
});

test("workers never see it", () => assert.deepEqual(setup({ CLOZ_WORKER: "1" }).on, {}));

test("listing, help and an empty drain are not delegation; a drain that launches is", () => {
	for (const c of [sh("cloz-spawn --queue"), sh("cloz-spawn --help | head"), sh("cloz-spawn --drain", false, "drained 0"), sh("cloz-queue drain", false, "drained 0")])
		assert.equal(isDelegation(c), false, c.command);
	for (const c of [sh("cloz-spawn --drain", false, "launched a\ndrained 1"), sh("cloz-queue drain", false, "launched a\ndrained 1"),
		sh("cloz-spawn --queue; cloz-spawn implement tdd a t.md"), sh("cloz-spawn --force implement tdd a t.md")])
		assert.equal(isDelegation(c), true, c.command);
});

test("a spawn under timeout is delegation", () => {
	for (const c of ["timeout 60 cloz-spawn x", "cd r; timeout -k 5 60s cloz-spawn x", "scripts/spawn.sh x"]) assert.equal(isDelegation(sh(c)), true, c);
});

test("cloz commands do not count after `cd;`, a newline, under timeout or by relative script path", () => {
	for (const c of ["cd r; cloz-status", "cd r\ncloz-status", "timeout 60 cloz-status", "scripts/status.sh", "bash ./scripts/status.sh a"])
		assert.equal(run([...times(19), sh(c)]).notices.length, 0, c);
	assert.equal(run([...times(19), sh("scripts/deploy.sh")]).notices.length, 1);
});
