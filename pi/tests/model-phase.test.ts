import { test } from "node:test";
import assert from "node:assert/strict";
import { phaseFor, target } from "../lib/model-phase.ts";

const pair = { think: "opus", routine: "sonnet" };
test("human, dead, blocked, budget think", () => {
	for (const t of ["human", "cloz-dead", "cloz-blocked", "cloz-budget"] as const) assert.equal(phaseFor(t), "think");
});
test("queue line: routine unless it filed a decision", () => {
	assert.equal(phaseFor("cloz-queue", "Queue: launched a"), "routine");
	assert.equal(phaseFor("cloz-queue", "Queue: decision filed for a (cloz-decide list)"), "think");
});
test("DONE report is routine", () => assert.equal(phaseFor("cloz-report", "STATUS: DONE\nCHECKS: ok"), "routine"));
test("FAIL / BLOCKED / NOTIFY HUMAN reports think", () => {
	assert.equal(phaseFor("cloz-report", "STATUS: FAIL"), "think");
	assert.equal(phaseFor("cloz-report", "BLOCKED (policy: x)"), "think");
	assert.equal(phaseFor("cloz-report", "STATUS: DONE\nNOTIFY HUMAN"), "think");
});
test("switches only within the pair and only on change", () => {
	assert.equal(target("routine", "opus", pair, true), "sonnet");
	assert.equal(target("think", "sonnet", pair, false), "opus");
	assert.equal(target("think", "opus", pair, true), undefined);
	assert.equal(target("routine", "haiku", pair, true), undefined); // manual /model choice wins
});
test("never downgrades a running turn", () => assert.equal(target("routine", "opus", pair, false), undefined));
test("a report without STATUS: DONE, or with a filed decision, thinks", () => {
	assert.equal(phaseFor("cloz-report", "Worker 01 reported but finish.sh failed (exit 1)"), "think");
	assert.equal(phaseFor("cloz-report", "STATUS: DONE\ndecision filed: 12"), "think");
	assert.equal(phaseFor("cloz-heartbeat"), "think");
});
