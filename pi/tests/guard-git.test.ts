import { test } from "node:test";
import assert from "node:assert/strict";
import guard, { stashes, TICKET_ESCAPE, flowStateInRepo } from "../extensions/guard.ts";
import { recognizeDestructiveCommands } from "../lib/vendor/gentle-pi/destructive-command-guard.ts";

test("stash is found however it is written; list and show are not", () => {
	for (const c of ["git stash", "git stash pop", "git stash -u", "cd r && git -C x stash push", "sh -c 'git stash'", "echo $(git stash create)"]) assert.ok(stashes(c), c);
	for (const c of ["git stash list", "git stash show -p", "git stash --help", "git status", "git commit -m 'no git stash'", "rg 'git stash' ."]) assert.ok(!stashes(c), c);
});

// every command of the deleted rules must be stopped (asked or refused) before it runs
test("force push and discarding checkouts are destructive commands", () => {
	for (const c of ["git push --force origin main", "git push origin main -f", "git push origin +main", "git checkout .", "git checkout -q HEAD .", "git checkout -- a.txt", "git checkout -f main", "git restore a.txt", "git reset --hard", "git clean -fdx"])
		assert.ok(recognizeDestructiveCommands(c).length > 0, c);
	for (const c of ["git push origin feature", "git checkout -b feature/x", "git checkout main"]) assert.equal(recognizeDestructiveCommands(c).length, 0, c);
});

test("ticket escape and flow state in the repo", () => {
	for (const c of ["CLOZ_ANY_TICKET=1 cloz-spawn quick-fix", "export CLOZ_ANY_TICKET=1"]) assert.ok(TICKET_ESCAPE.test(c), c);
	assert.ok(!TICKET_ESCAPE.test("rg CLOZ_ANY_TICKET=1 scripts"));
	for (const p of ["inbox/a.md", "/r/.cloz/done/x", "decisions/log.jsonl"]) assert.ok(flowStateInRepo(p, "/r"), p);
	for (const p of ["docs/decisions/a.md", "/home/u/.local/state/cloz/inbox/a.md", "scripts/decide.sh"]) assert.ok(!flowStateInRepo(p, "/r"), p);
});

test("the guard refuses them in workers only", async () => {
	const call = async (worker: string, toolName: string, input: object) => {
		const before = process.env.CLOZ_WORKER;
		process.env.CLOZ_WORKER = worker;
		let handler: any;
		guard({ on: (name: string, h: unknown) => { if (name === "tool_call") handler = h; }, events: { emit() {} } } as any);
		process.env.CLOZ_WORKER = before ?? "";
		return handler({ toolName, input }, { cwd: "/r", hasUI: false });
	};
	assert.match((await call("1", "bash", { command: "git stash" })).reason, /[Cc]ommit on your own branch/);
	assert.ok((await call("1", "write", { path: "inbox/a.md" })).block);
	assert.equal(await call("1", "bash", { command: "git stash list" }), undefined);
	assert.equal(await call("", "bash", { command: "git stash" }), undefined);
});
