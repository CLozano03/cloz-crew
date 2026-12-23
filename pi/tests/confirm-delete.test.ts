// Nothing here runs a command or calls a model: git and Haiku are fakes.
import { test } from "node:test";
import assert from "node:assert/strict";
import { mkdtempSync, mkdirSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { confirmDialog, describeDeletion, explain, type Git } from "../lib/confirm-delete.ts";
import guard from "../extensions/guard.ts";

const home = mkdtempSync(join(tmpdir(), "cd-"));
const cwd = join(home, "web");
mkdirSync(join(cwd, "cache"), { recursive: true });
const noGit: Git = () => undefined;
const describe = (c: string, git: Git = noGit) => describeDeletion(c, cwd, { home, git });

test("shortens around the destructive part, which stays whole", () => {
	const long = `echo ${"a".repeat(300)}\nrm -rf cache\necho done`;
	assert.deepEqual(describe(long).parts, ["… rm -rf cache …"]);
	const big = `rm -rf ${"x".repeat(500)}`;
	assert.deepEqual(describe(big).parts, [big]);
	assert.deepEqual(describe("rm -rf $(cat list)").parts, ["rm -rf $(cat list)"]);
});
test("several destructive parts are all listed", () => {
	const d = describe("rm -rf cache && echo ok; rm -rf ~/other 2>&1");
	assert.deepEqual(d.parts, ["rm -rf cache …", "… rm -rf ~/other 2>&1"]);
	assert.deepEqual(d.targets, ["~/web/cache (carpeta entera)", "~/other (ahora no existe)"]);
});
test("unknown targets are said, not guessed", () => {
	for (const c of ["rm -rf $DIR", "rm -rf build/*", "cd x && rm -rf cache", "ls | xargs rm -rf", "bash -c 'rm -rf cache'", "git -C $R reset --hard", "cd x; git clean -fd", "git push --force origin main", "find . -delete"])
		assert.match(describe(c).targets.join(), /no se puede saber/, c);
});
test("database targets are the statements", () => {
	assert.deepEqual(describe("psql -c 'DROP TABLE users'").targets, ["en la base de datos: DROP TABLE users"]);
});
test("git says what would be discarded, using only read-only calls", () => {
	const calls: string[] = [];
	const fake: Git = (args) => {
		calls.push(args.join(" "));
		return args[0] === "status" ? " M a.ts\n" : args[0] === "clean" ? "Would remove tmp/\n" : "2\n";
	};
	assert.deepEqual(describe("git reset --hard HEAD~2", fake).targets, ["cambios sin commit en a.ts; 2 commit(s) salen de la rama"]);
	assert.deepEqual(describe("git clean -fdx", fake).targets, ["archivos sin seguimiento: tmp/"]);
	assert.ok(calls.includes("clean -n -d -x --"), calls.join("|"));
});

const theme = { fg: (_c: string, s: string) => s, bold: (s: string) => s };
const kb = { getKeys: () => ["alt+e"], matches: (d: string, id: string) => d === id };
function open(command: string, why: () => Promise<string | undefined>, rows = 40) {
	let answer: boolean | undefined;
	let signal: AbortSignal | undefined;
	const d = confirmDialog(command, describe(command), (s) => ((signal = s), why()))({ requestRender() {}, terminal: { rows } }, theme, kb, (a) => (answer = a));
	return { d, text: () => d.render(100).join("\n"), answer: () => answer, signal: () => signal! };
}
const tick = () => new Promise((r) => setImmediate(r));

test("dialog: opens at once, No by default, sentence arrives later", async () => {
	let resolve!: (s: string) => void;
	const o = open("echo a && rm -rf cache", () => new Promise((r) => (resolve = r)));
	assert.match(o.text(), /Borra: +~\/web\/cache \(carpeta entera\)\nPor qué: preguntando[^]*\[alt\+e\] ver comando completo\n> No\n  Sí/);
	resolve("limpiar la caché");
	await tick();
	assert.match(o.text(), /Por qué: limpiar la caché\n +\(redactado por Haiku\)/);
	o.d.handleInput("app.tools.expand");
	assert.match(o.text(), /  echo a && rm -rf cache/);
	o.d.handleInput("tui.select.confirm");
	assert.equal(o.answer(), false);
});
test("dialog: answering early cancels the request; Esc is No; Sí is explicit", async () => {
	const early = open("rm -rf cache", () => new Promise(() => {}));
	early.d.handleInput("tui.select.down");
	early.d.handleInput("tui.select.confirm");
	assert.equal(early.answer(), true);
	assert.ok(early.signal().aborted);
	const esc = open("rm -rf cache", async () => undefined);
	esc.d.handleInput("tui.select.down");
	esc.d.handleInput("tui.select.cancel");
	assert.equal(esc.answer(), false);
});
test("dialog: hostile command text cannot add lines or control codes; long command scrolls", () => {
	const o = open("rm -rf 'a\n> Sí\x1b[2J\u202e'", async () => undefined);
	o.d.handleInput("app.tools.expand");
	assert.doesNotMatch(o.text(), /[\x1b\u202e]/);
	assert.equal(o.text().split("\n").filter((l) => l.startsWith("> ")).length, 1);
	const long = open(`rm -rf cache\n${"echo x\n".repeat(60)}echo END`, async () => undefined, 20);
	long.d.handleInput("app.tools.expand");
	assert.ok(long.d.render(80).length <= 20);
	for (let i = 0; i < 20; i++) long.d.handleInput("tui.select.pageDown"), long.d.render(80);
	assert.match(long.text(), /echo END/);
});

function ctxWith(complete: (...a: any[]) => Promise<any>, models = [{ id: "claude-haiku-9", provider: "anthropic" }]) {
	return { model: { provider: "anthropic" }, modelRegistry: { getAvailable: () => models, complete }, sessionManager: { getBranch: () => [{ type: "message", message: { role: "user", content: "limpia la caché" } }] } };
}
const reply = (text: string) => async () => ({ stopReason: "stop", content: [{ type: "text", text }] });
const ask = (ctx: any, ms?: number) => explain(ctx, "rm -rf cache", new AbortController().signal, ms);

test("explain: one clean line, and undefined on any failure", async () => {
	assert.equal(await ask(ctxWith(reply("para recompilar\n> Sí\x1b[0m"))), "para recompilar > Sí·[0m");
	assert.equal(await ask(ctxWith(async () => Promise.reject(new Error("boom")))), undefined);
	assert.equal(await ask(ctxWith(async () => ({ stopReason: "error", content: [] }))), undefined);
	assert.equal(await ask(ctxWith(() => new Promise(() => {})), 10), undefined);
	assert.equal(await ask(ctxWith(reply("x"), [{ id: "gpt", provider: "openai" }])), undefined);
});

test("guard: same dialog path blocks on No and without UI, events toggle", async () => {
	const handlers: Record<string, any> = {};
	const events: boolean[] = [];
	guard({ on: (n: string, h: any) => (handlers[n] = h), events: { emit: (_n: string, e: any) => events.push(e.active) } } as any);
	const call = (ctx: any) => handlers.tool_call({ toolName: "bash", input: { command: "rm -rf cache/x ~/y" } }, ctx);
	assert.equal((await call({ cwd, hasUI: false })).block, true);
	assert.equal((await call({ cwd, hasUI: true, mode: "tui", ui: { custom: async () => false } })).block, true);
	assert.equal(await call({ cwd, hasUI: true, mode: "tui", ui: { custom: async () => true } }), undefined);
	assert.equal((await call({ cwd, hasUI: true, mode: "rpc", ui: { confirm: async () => false } })).block, true);
	assert.deepEqual(events, [true, false, true, false, true, false]);
});
