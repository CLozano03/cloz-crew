import { test, mock } from "node:test";
import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { mkdirSync, mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import crewInbox from "../extensions/crew-inbox.ts";

const SCRIPTS = join(import.meta.dirname, "..", "..", "scripts");
const flush = async () => { for (let i = 0; i < 20; i++) await new Promise((r) => setImmediate(r)); };

/** One report through the inbox with a fake Pi; returns every message sent. */
async function deliver(o: { tokens?: number | null; id?: string; wt?: string; out?: string; merged?: boolean; env?: string; conf?: string }) {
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
				if (args[1] === "--orphans") return { code: 0, stdout: "" }; // the sweep at start: nothing left behind
				if (!args[0].endsWith("finish.sh")) return { code: 0, stdout: "" };
				rmSync(join(dir, "wt", `${o.wt ?? id}.env`), { force: true }); // finish.sh drops the worktree after merging
				return { code: 0, stdout: o.out ?? "STATUS: DONE\n" };
			},
			sendMessage: (m: { content: string }) => sent.push(m.content),
		} as never);
		await on.session_start({}, { cwd: dir, getContextUsage: () => (o.tokens === undefined ? undefined : { tokens: o.tokens }) });
		if (o.merged !== false) writeFileSync(join(dir, "wt", `${o.wt ?? id}.env`), "");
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

/** What the real finish.sh prints for this report. */
function finishOutput(report: string): string {
	const dir = mkdtempSync(join(tmpdir(), "finish-"));
	try {
		writeFileSync(join(dir, "herdr"), "#!/bin/sh\nexit 1\n", { mode: 0o755 }); // never touch real panes
		const env = { PATH: `${dir}:${process.env.PATH}`, HOME: dir, CLOZ_HOME: dir, CLOZ_AUTO_REVIEW: "0" };
		execFileSync("git", ["init", "-q", dir], { env });
		const state = execFileSync("bash", ["-c", '. "$0"; printf %s "$CLOZ_DIR"', join(SCRIPTS, "lib.sh")], { cwd: dir, env, encoding: "utf8" });
		writeFileSync(join(state, "inbox", "01-a.md"), report);
		return execFileSync("bash", [join(SCRIPTS, "finish.sh"), "01-a"], { cwd: dir, env, encoding: "utf8" });
	} finally {
		rmSync(dir, { recursive: true, force: true });
	}
}

test("a report without trailing newline that finish.sh blocks gets no line", async () => {
	const out = finishOutput("STATUS: DONE"); // no evidence
	assert.match(out, /BLOCKED \(policy: DONE without evidence/);
	assert.equal(await notice({ tokens: 500_000, out }), undefined);
});

test("quoted ROTATE_AT in budget.conf, as the shell reads it", async () => {
	for (const q of ['"', "'"]) {
		assert.equal(await notice({ tokens: 500_000, conf: `ROTATE_AT=${q}0${q}\n` }), undefined);
		assert.equal(await notice({ tokens: 999, conf: `ROTATE_AT=${q}1000${q}\n` }), undefined);
		assert.ok(await notice({ tokens: 1000, conf: `ROTATE_AT=${q}1000${q}\n` }));
	}
});

test("no line: unknown usage, FAIL, BLOCKED by policy, nothing merged", async () => {
	const tokens = 500_000;
	assert.equal(await notice({ tokens: null }), undefined);
	assert.equal(await notice({}), undefined);
	assert.equal(await notice({ tokens, out: "STATUS: FAIL\n" }), undefined);
	assert.equal(await notice({ tokens, out: "STATUS: BLOCKED\n" }), undefined);
	assert.equal(await notice({ tokens, out: "STATUS: DONE\nSTATUS: BLOCKED (policy: merge conflict)\n" }), undefined);
	assert.equal(await notice({ tokens, merged: false }), undefined);
});

test("a review's DONE that merges its ticket gets the line", async () => {
	assert.ok(await notice({ tokens: 90_000, id: "01-a-review", wt: "01-a" }));
});

test("a ticket named -review finds its own worktree", async () => {
	assert.ok(await notice({ tokens: 90_000, id: "02-merge-after-review" }));
});
