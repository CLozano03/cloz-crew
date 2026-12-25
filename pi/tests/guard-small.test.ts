import { test } from "node:test";
import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { mkdirSync, mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { fileURLToPath } from "node:url";
import guard, { ticketsApproved } from "../extensions/guard.ts";

const LIB = fileURLToPath(new URL("../../scripts/lib.sh", import.meta.url));
const SMALL = fileURLToPath(new URL("../../scripts/small.sh", import.meta.url));

function orchestrator() {
	const handlers: Record<string, any> = {};
	guard({ on: (name: string, h: unknown) => { handlers[name] = h; }, events: { emit() {} } } as any);
	handlers.input({ text: "/skill:cloz-orchestrate" });
	return handlers.tool_call;
}

test("small task open: the orchestrator edits without a dialog, within the limits", async () => {
	const dir = mkdtempSync(join(tmpdir(), "small-"));
	const env = { ...process.env };
	for (const k of Object.keys(process.env)) if (k.startsWith("CLOZ_") && k !== "CLOZ_PI_PREFS") delete process.env[k];
	process.env.CLOZ_HOME = join(dir, "home");
	const repo = join(dir, "repo");
	try {
		mkdirSync(repo);
		execFileSync("git", ["init", "-q"], { cwd: repo });
		writeFileSync(join(repo, "a.py"), "one\n");
		let asked = 0;
		const call = orchestrator();
		const run = (toolName: string, input: object) => call({ toolName, input }, { cwd: repo, hasUI: true, ui: { confirm: async () => (asked++, false) } });
		const edit = (newText: string) => run("edit", { path: "a.py", edits: [{ oldText: "one", newText }] });
		assert.ok((await edit("two")).block); // none open: today's confirm
		assert.equal(asked, 1);
		execFileSync(SMALL, ["start", "t"], { cwd: repo });
		assert.equal(await edit("two"), undefined);
		assert.match((await edit("x\n".repeat(151))).reason, /150.*cloz-plan/);
		assert.match((await run("write", { path: "install.sh", content: "x" })).reason, /risky path.*cloz-plan/);
		// pi strips "@" and expands "~" before writing: the guard judges that path
		assert.match((await run("write", { path: "@install.sh", content: "x" })).reason, /risky path/);
		assert.match((await run("write", { path: "@.git/hooks/pre-commit", content: "x" })).reason, /not a repo file/);
		assert.equal(asked, 1);
		process.env.HOME = join(dir, "userhome");
		assert.ok((await run("write", { path: "@~/notes.txt", content: "x" })) === undefined); // outside the repo, as without "~"
		// a refusal with nothing on stdout is still a refusal
		writeFileSync(join(dir, "broken.sh"), "exit 1\n");
		process.env.BASH_ENV = join(dir, "broken.sh");
		assert.ok((await edit("two"))?.block);
		delete process.env.BASH_ENV;
		assert.ok((await run("write", { path: ".env", content: "x" })).block); // sensitive paths still ask
		assert.equal(asked, 2);
	} finally {
		process.env = env;
		rmSync(dir, { recursive: true, force: true });
	}
});

test("one small ticket is written with no approval; a second one is not", () => {
	const dir = mkdtempSync(join(tmpdir(), "small-"));
	const env = { ...process.env };
	for (const k of Object.keys(process.env)) if (k.startsWith("CLOZ_")) delete process.env[k];
	process.env.CLOZ_HOME = join(dir, "home");
	try {
		const issues = join(dir, ".scratch/small-x/issues");
		assert.ok(ticketsApproved(join(issues, "01-a.md"), dir));
		assert.ok(!ticketsApproved(join(dir, ".scratch/big/issues/01-a.md"), dir));
		mkdirSync(issues, { recursive: true });
		writeFileSync(join(issues, "01-a.md"), "# a\n");
		assert.ok(ticketsApproved(join(issues, "01-a.md"), dir));
		assert.ok(!ticketsApproved(join(issues, "02-b.md"), dir));
		execFileSync("git", ["init", "-q"], { cwd: dir });
		writeFileSync(join(issues, "02-fix-a.md"), `Fix-of: ${join(issues, "01-a.md")}\n`);
		assert.ok(!ticketsApproved(join(issues, "01-a.md"), dir)); // hand-written: no claim
		const state = execFileSync("bash", ["-c", `. "${LIB}" && echo "$CLOZ_DIR"`], { cwd: dir, encoding: "utf8" }).trim();
		mkdirSync(join(state, "fixes"), { recursive: true });
		writeFileSync(join(state, "fixes/01-a-1"), "1-2 02-fix-a\n");
		assert.ok(ticketsApproved(join(issues, "01-a.md"), dir));
		assert.ok(!ticketsApproved(join(issues, "03-b.md"), dir));
	} finally { process.env = env; rmSync(dir, { recursive: true, force: true }); }
});
