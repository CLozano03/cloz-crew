import { test } from "node:test";
import assert from "node:assert/strict";
import { decide, kickoffPrompt, relevoPrompt } from "../lib/rotate.ts";

const base = { state: "idle", tokens: 10_000, threshold: 150_000, relevoFresh: false } as const;
test("below threshold does nothing", () => assert.deepEqual(decide(base), { action: "none", next: "idle" }));
test("disabled (threshold 0) never acts", () =>
	assert.equal(decide({ ...base, tokens: 999_999, threshold: 0 }).action, "none"));
test("unknown usage does nothing", () => assert.equal(decide({ ...base, tokens: null }).action, "none"));
test("over threshold asks for the handoff once", () =>
	assert.deepEqual(decide({ ...base, tokens: 150_000 }), { action: "ask-relevo", next: "awaiting-relevo" }));
test("handoff written -> rotate", () =>
	assert.deepEqual(decide({ ...base, state: "awaiting-relevo", relevoFresh: true }), { action: "rotate", next: "idle" }));
test("handoff missing -> give up, and stay quiet afterwards", () => {
	assert.deepEqual(decide({ ...base, state: "awaiting-relevo" }), { action: "give-up", next: "failed" });
	assert.deepEqual(decide({ ...base, state: "failed", tokens: 190_000 }), { action: "none", next: "failed" });
});
test("kickoff rebuilds state from scripts and prefs.md", () => {
	const k = kickoffPrompt("/h.md");
	for (const w of ["/h.md", "cloz-status", "cloz-decide list", "prefs.md"]) assert.ok(k.includes(w), w);
});
test("handoff asks only for next step and non-file context", () => {
	const r = relevoPrompt("/h.md");
	assert.ok(/next step/.test(r));
	assert.ok(!/tasks in flight|open decisions|preferences/.test(r));
});
