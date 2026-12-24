// Nothing here runs a command or calls a model: git and Haiku are fakes.
import { test } from "node:test";
import assert from "node:assert/strict";
import { mkdtempSync, mkdirSync, symlinkSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { confirmDialog, describeDeletion, explain, type Git } from "../lib/confirm-delete.ts";
import guard from "../extensions/guard.ts";

const home = mkdtempSync(join(tmpdir(), "cd-"));
const cwd = join(home, "web");
mkdirSync(join(cwd, "cache"), { recursive: true });
const noGit: Git = () => undefined;
const UNKNOWN = "no se sabe qué borra: mira el comando entero";
const describe = (c: string, git: Git = noGit) => describeDeletion(c, cwd, { home, git });

test("shortens around the destructive part, which stays whole", () => {
	const long = `echo ${"a".repeat(300)}\nrm -rf cache\necho done`;
	assert.deepEqual(describe(long).parts, ["… rm -rf cache …"]);
	const big = `rm -rf ${"x".repeat(500)}`;
	assert.deepEqual(describe(big).parts, [big]);
});
test("a command the shortener does not fully understand is not cut", () => {
	for (const c of [
		"echo a; rm -rf `ls; echo cache` x", "echo a; rm -rf <(ls | head) x", "echo a; rm -rf x >| log; echo b",
		"rm -rf $(cat list); echo b", "echo a; rm -rf 'cache'", "rm -rf cache 2>&1; echo b", "echo a; rm -rf cache \\\n  important", "ls | xargs rm -rf", "for f in a b; do rm -rf cache; done",
	])
		assert.deepEqual(describe(c).parts, [], c);
});
test("several destructive parts are all listed; a partial target list is never shown", () => {
	const d = describe("rm -rf cache && echo ok; rm -rf ~/other");
	assert.deepEqual(d.parts, ["rm -rf cache …", "… rm -rf ~/other"]);
	assert.deepEqual(d.targets, [UNKNOWN]);
	assert.deepEqual(describe("rm -rf cache ~/other").targets, ["~/web/cache (carpeta entera)", "~/other (ahora no existe)"]);
	assert.deepEqual(describe("rm -rf cache nowhere/x").targets, [UNKNOWN]);
});
test("symlinks and .. are resolved as the system does", () => {
	mkdirSync(join(home, "outside", "data"), { recursive: true });
	symlinkSync(join(home, "outside", "data"), join(cwd, "link"));
	assert.deepEqual(describe("rm -rf link/../data").targets, ["~/outside/data (carpeta entera)"]);
	assert.deepEqual(describe("rm -rf link/").targets, ["~/outside/data (carpeta entera)"]);
	assert.deepEqual(describe("rm -rf link").targets, ["~/web/link (enlace)"]);
});
test("anything but one plain literal command cannot be known", () => {
	const never: Git = () => assert.fail("git was asked");
	for (const c of [
		"rm -rf $DIR", "rm -rf build/*", "rm -rf 'cache'", "cd x && rm -rf cache", "ls | xargs rm -rf", "bash -c 'rm -rf cache'", "echo $(rm -rf cache)", "sudo rm -rf cache", "rm -rf ~root/x", "find . -delete",
		"export GIT_DIR=/e/.git; git reset --hard", "git -c core.worktree=/e reset --hard", "git -C x reset --hard", "git reset --hard HEAD~2", "git clean -ffd", "git clean -fd src", "git branch -D -r origin/only", "git push --force origin main", "git stash clear",
		"psql -c 'DROP TABLE \"users\"'", "psql -h prod.example.com -c 'DROP TABLE users'", "psql -f migrate.sql -c 'DROP TABLE tmp'",
	])
		assert.deepEqual(describe(c, never).targets, [UNKNOWN], c);
});
test("git says what would be discarded, only after checking", () => {
	const calls: string[] = [];
	const fake: Git = (args) => {
		calls.push(args.join(" "));
		if (args[0] === "ls-files") return "H a.ts\n";
		return args[0] === "status" ? " M a.ts\n" : "Would remove tmp/\nWould skip repository sub/\n";
	};
	assert.deepEqual(describe("git reset --hard", fake).targets, ["cambios sin commit en a.ts"]);
	assert.deepEqual(describe("git clean -fdx", fake).targets, ["archivos sin seguimiento: tmp/"]);
	assert.deepEqual(calls, ["status --porcelain -uno", "ls-files -v -- :/", "clean -n -d -x"]);
	assert.match(describe("git reset --hard").targets[0], /no se sabe qué borra/);
	assert.match(describe("git clean -fd").targets[0], /no se sabe qué borra/);
});

test("git listing nothing is never reported as nothing to lose", () => {
	assert.deepEqual(describe("git reset --hard", () => "").targets, [UNKNOWN]);
	assert.deepEqual(describe("git clean -fd", () => "").targets, [UNKNOWN]);
});
test("assume-unchanged or skip-worktree files make the answer unknown", () => {
	for (const flag of ["h", "S", "s"]) {
		const fake: Git = (args) => (args[0] === "status" ? " M a.ts\n" : `H a.ts\n${flag} b.ts\n`);
		assert.deepEqual(describe("git reset --hard", fake).targets, [UNKNOWN], flag);
	}
});
test("git speaks C even when the user does not", () => {
	const bin = mkdtempSync(join(tmpdir(), "cd-git-"));
	writeFileSync(join(bin, "git"), '#!/bin/sh\nif [ "$LC_ALL" = C ]; then echo "Would remove a.txt"; else echo "Se borraría a.txt"; fi\n', { mode: 0o755 });
	const saved = { ...process.env };
	Object.assign(process.env, { PATH: `${bin}:${saved.PATH}`, LANGUAGE: "es", LC_ALL: "es_ES.UTF-8" });
	try {
		assert.deepEqual(describeDeletion("git clean -fd", cwd, { home }).targets, ["archivos sin seguimiento: a.txt"]);
	} finally {
		process.env = saved;
	}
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
	const before = o.d.render(100).length;
	assert.match(o.text(), /¿Borrar\?[^]*no se sabe qué borra: mira el comando entero[^]*\$ … rm -rf cache[^]*Motivo: …[^]*› No       Sí     alt\+e comando entero/);
	resolve("limpiar la caché");
	await tick();
	assert.match(o.text(), /Motivo \(según Haiku\): limpiar la caché/);
	assert.equal(o.d.render(100).length, before, "nothing moves when the sentence arrives");
	o.d.handleInput("app.tools.expand");
	assert.match(o.text(), /\$ echo a && rm -rf cache/);
	o.d.handleInput("tui.select.confirm");
	assert.equal(o.answer(), false);
});
test("dialog: answering early cancels the request; Esc is No; Sí is explicit", async () => {
	const early = open("rm -rf cache", () => new Promise(() => {}));
	assert.match(early.text(), /~\/web\/cache +│\n│ carpeta entera/);
	early.d.handleInput("\x1b[C");
	assert.match(early.text(), /  No     › Sí/);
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
	assert.equal(o.text().split("\n").filter((l) => !/^[│┌├└].*[│┐┤┘]$/.test(l)).length, 0);
	const long = open(`rm -rf cache\n${"echo x\n".repeat(60)}echo END`, async () => undefined, 20);
	long.d.handleInput("app.tools.expand");
	assert.ok(long.d.render(80).length <= 20);
	for (let i = 0; i < 20; i++) long.d.handleInput("tui.select.pageDown"), long.d.render(80);
	assert.match(long.text(), /echo END/);
});

function ctxWith(complete: (...a: any[]) => Promise<any>, models = [{ id: "claude-haiku-9", provider: "anthropic" }]) {
	return { model: { provider: "anthropic" }, modelRegistry: { getAvailable: () => models, streamSimple: (_m: any, _c: any, o: any) => (assert.equal(o.reasoning, undefined, "thinking eats the 200 tokens"), { result: complete }) }, sessionManager: { getBranch: () => [{ type: "message", message: { role: "user", content: "limpia la caché" } }] } };
}
const reply = (text: string) => async () => ({ stopReason: "stop", content: [{ type: "text", text }] });
const ask = (ctx: any, ms?: number) => explain(ctx, "rm -rf cache", new AbortController().signal, ms);

test("dialog: a long command shown whole starts with what is known and scrolls to its end", () => {
	const o = open(`echo 'a'\n${"echo x\n".repeat(60)}rm -rf cache`, async () => undefined, 20);
	assert.match(o.text(), /no se sabe qué borra[^]*Motivo:[^]*\$ echo 'a'/);
	assert.doesNotMatch(o.text(), /alt\+e comando/);
	assert.ok(o.d.render(80).length <= 20);
	for (let i = 0; i < 20; i++) o.d.handleInput("tui.select.pageDown"), o.d.render(80);
	assert.match(o.text(), /rm -rf cache/);
});

test("explain: one clean line, and undefined on any failure", async () => {
	assert.equal(await ask(ctxWith(reply("para recompilar\n> Sí\x1b[0m"))), "para recompilar > Sí·[0m");
	assert.equal(await ask(ctxWith(async () => Promise.reject(new Error("boom")))), undefined);
	assert.equal(await ask(ctxWith(async () => ({ stopReason: "error", content: [] }))), undefined);
	assert.equal(await ask(ctxWith(() => new Promise(() => {})), 10), undefined);
	assert.equal(await ask(ctxWith(reply("x"), [{ id: "gpt", provider: "openai" }])), undefined);
});
test("explain: the conversation never goes to a second provider", async () => {
	const other = { ...ctxWith(async () => assert.fail("sent")), model: { provider: "openai" } };
	assert.equal(await ask(other), undefined);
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
