import { test } from "node:test";
import assert from "node:assert/strict";
import { HERDR_LAUNCH } from "../extensions/guard.ts";

test("raw herdr launch verbs are matched", () => {
	for (const c of ["herdr agent start x --kind pi", "cd a && herdr pane split p", "herdr tab create --label x", "herdr pane run p 'ls'"]) assert.ok(HERDR_LAUNCH.test(c), c);
});
test("cloz-spawn and read-only herdr pass", () => {
	for (const c of ["cloz-spawn implement tdd t1 x.md", "herdr agent read w --lines 30", "herdr tab list", "herdr agent prompt w hi"]) assert.ok(!HERDR_LAUNCH.test(c), c);
});
import { ORCH_MARK, orchestratorMayWrite } from "../extensions/guard.ts";
test("orchestrator mode markers", () => {
	for (const t of ["/skill:cloz-orchestrate go", "cloz-spawn implement tdd t1 x.md", "cd x && cloz-spawn a", "/h/skills/cloz-orchestrate/SKILL.md"]) assert.ok(ORCH_MARK.test(t), t);
	assert.ok(!ORCH_MARK.test("fix the cloz-orchestrate docs"));
});
test("orchestrator may write tickets and notes, not code", () => {
	for (const p of [".scratch/f/issues/01-a.md", "/r/.scratch/f/spec.md", "inbox/x.md", "/home/u/.local/state/cloz/x"]) assert.ok(orchestratorMayWrite(p, "/r"), p);
	for (const p of ["packages/ui/table.tsx", "/r/src/a.ts"]) assert.ok(!orchestratorMayWrite(p, "/r"), p);
});
import { DENY_PATTERNS } from "../extensions/guard.ts";
test("DENY patterns block push/merge/send and allow read-only git/gh", () => {
	for (const [a, c] of [["push", "git push origin x"], ["push", "cd r && git push"], ["merge", "gh pr merge 3 --squash"], ["send", "cloz-send agent hi"]]) assert.ok(DENY_PATTERNS[a].test(c), c);
	for (const c of ["git status", "git pull", "gh pr view 3"]) for (const p of Object.values(DENY_PATTERNS)) assert.ok(!p.test(c), c);
});
import { PHASE_APPROVE, ticketsApproved } from "../extensions/guard.ts";
import { mkdtempSync, mkdirSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
test("planning gates: approve command matched; issues need approved tickets", () => {
	assert.ok(PHASE_APPROVE.test("cloz-phase approve spec") && PHASE_APPROVE.test("cd r && cloz-phase approve tickets"));
	assert.ok(!PHASE_APPROVE.test("cloz-phase show"));
	const r = mkdtempSync(join(tmpdir(), "ph-")); mkdirSync(join(r, ".scratch/f/issues"), { recursive: true });
	assert.ok(!ticketsApproved(".scratch/f/issues/01-a.md", r));
	assert.ok(ticketsApproved(".scratch/f/spec.md", r));
	writeFileSync(join(r, ".scratch/f/.approved"), "spec\ntickets\n");
	assert.ok(ticketsApproved(".scratch/f/issues/01-a.md", r));
});
