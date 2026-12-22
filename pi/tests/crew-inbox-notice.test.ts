import { test, mock } from "node:test";
import assert from "node:assert/strict";
import { mkdirSync, mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import crewInbox from "../extensions/crew-inbox.ts";

const flush = async () => { for (let i = 0; i < 20; i++) await new Promise((r) => setImmediate(r)); };

/** One report through the inbox with a fake Pi; returns every message sent. */
async function deliver(o: { tokens?: number | null; id?: string; out?: string; merged?: boolean; env?: string; conf?: string }) {
	const dir = mkdtempSync(join(tmpdir(), "notice-"));
	for (const d of ["inbox", "panes", "wt", ".config/cloz"]) mkdirSync(join(dir, d), { recursive: true });
	const saved = { ...process.env };
	Object.assign(process.env, { HERDR_ENV: "1", HOME: dir });
	delete process.env.CLOZ_WORKER;
	delete process.env.HERDR_PANE_ID;
	delete process.env.CLOZ_ROTATE_AT;
	if (o.env !== undefined) process.env.CLOZ_ROTATE_AT = o.env;
	if (o.conf !== undefined) writeFileSync(join(dir, ".config/cloz/budget.conf"), o.conf);
	mock.timers.enable({ apis: ["setInterval"] });
	try {
		const id = o.id ?? "01-a";
		const on: Record<string, Function> = {};
		const sent: string[] = [];
		crewInbox({
			on: (e: string, f: Function) => (on[e] = f),
			registerCommand: () => {},
			events: { on: () => () => {} },
			exec: async (_cmd: string, args: string[]) => {
				if (args[1]?.includes("CLOZ_DIR")) return { code: 0, stdout: dir };
				if (!args[0].endsWith("finish.sh")) return { code: 0, stdout: "" };
				rmSync(join(dir, "wt", `${id}.env`), { force: true }); // finish.sh drops the worktree after merging
				return { code: 0, stdout: o.out ?? "STATUS: DONE\n" };
			},
			sendMessage: (m: { content: string }) => sent.push(m.content),
		} as never);
		await on.session_start({}, { cwd: dir, getContextUsage: () => (o.tokens === undefined ? undefined : { tokens: o.tokens }) });
		if (o.merged !== false) writeFileSync(join(dir, "wt", `${id}.env`), "");
		writeFileSync(join(dir, "inbox", `${id}.md`), "STATUS: DONE\n");
		mock.timers.tick(4000);
		await flush();
		await on.session_shutdown();
		return sent;
	} finally {
		mock.timers.reset();
		for (const k of Object.keys(process.env)) if (!(k in saved)) delete process.env[k];
		Object.assign(process.env, saved); // keep the real env object: homedir() reads it
		rmSync(dir, { recursive: true, force: true });
	}
}

/** The notice line of the one report message, or undefined. */
async function notice(o: Parameters<typeof deliver>[0]) {
	const sent = await deliver(o);
	assert.equal(sent.length, 1, "the notice never starts a turn of its own");
	return sent[0].split("\n").find((l) => l.includes("/corte"));
}

test("default threshold 80000: below, at and above", async () => {
	assert.equal(await notice({ tokens: 79_999 }), undefined);
	assert.match((await notice({ tokens: 80_000 }))!, /80000 tokens/);
	assert.match((await notice({ tokens: 93_500 }))!, /93500 tokens/);
});

test("CLOZ_ROTATE_AT wins over ROTATE_AT; 0 turns it off", async () => {
	const conf = "ROTATE_AT=1000   # comment\n";
	assert.ok(await notice({ tokens: 1000, conf }));
	assert.equal(await notice({ tokens: 1000, conf, env: "2000" }), undefined);
	assert.equal(await notice({ tokens: 500_000, conf, env: "0" }), undefined);
	assert.equal(await notice({ tokens: 500_000, conf: "ROTATE_AT=0\n" }), undefined);
});

test("no line: unknown usage, review, FAIL, BLOCKED by policy, nothing merged", async () => {
	const tokens = 500_000;
	assert.equal(await notice({ tokens: null }), undefined);
	assert.equal(await notice({}), undefined);
	assert.equal(await notice({ tokens, id: "01-a-review" }), undefined);
	assert.equal(await notice({ tokens, out: "STATUS: FAIL\n" }), undefined);
	assert.equal(await notice({ tokens, out: "STATUS: BLOCKED\n" }), undefined);
	assert.equal(await notice({ tokens, out: "STATUS: DONE\nSTATUS: BLOCKED (policy: merge conflict)\n" }), undefined);
	assert.equal(await notice({ tokens, merged: false }), undefined);
});
