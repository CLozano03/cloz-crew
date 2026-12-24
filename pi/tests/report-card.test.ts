import { test } from "node:test";
import assert from "node:assert/strict";
import { visibleWidth } from "@earendil-works/pi-tui";
import { parseCard, renderCard } from "../lib/report-card.ts";

const report = (id: string, body: string) => `Worker ${id} reported (pushed, no cloz-await needed):\n${body}`;
const card = (body: string, type = "cloz-report") => parseCard(type, report("01-a", body));

test("status, id and gist of DONE, FAIL, BLOCKED", () => {
	for (const s of ["DONE", "FAIL", "BLOCKED"])
		assert.deepEqual(card(`STATUS: ${s}\nCHANGED: x\nNOTES: first\nNOTES: second`), { status: s, id: "01-a", gist: "first", human: s !== "DONE" });
});
test("a policy or merge failure appended by finish.sh wins over the worker's DONE", () => {
	const c = card("STATUS: DONE\nNOTES: all good\nSTATUS: BLOCKED (policy: merge conflict)");
	assert.equal(c.status, "BLOCKED");
	assert.equal(c.human, true);
});
test("finish.sh failed is a FAIL that needs the human", () => {
	const c = parseCard("cloz-report", "Worker 01-a reported but finish.sh failed (exit 1): boom\nRun: bash finish.sh 01-a");
	assert.deepEqual(c, { status: "FAIL", id: "01-a", gist: "boom", human: true });
});
test("no NOTES: the first other line; NOTES on its own line: the next one", () => {
	assert.equal(card("STATUS: DONE\nCHANGED: x").gist, "CHANGED: x");
	assert.equal(card("STATUS: DONE\nNOTES:\n- the point").gist, "- the point");
});
test("other types", () => {
	assert.deepEqual(parseCard("cloz-queue", "launched 02-b"), { status: "QUEUE", id: "", gist: "launched 02-b", human: false });
	assert.deepEqual(parseCard("cloz-blocked", "Worker 01-a is BLOCKED (dialog). Run x."), { status: "BLOCKED", id: "01-a", gist: "Worker 01-a is BLOCKED (dialog). Run x.", human: true });
	assert.equal(parseCard("cloz-dead", "01-a: agent gone, no report\nNOTIFY HUMAN: x").id, "01-a");
	assert.equal(parseCard("cloz-budget", "!! over").human, true);
	assert.equal(parseCard("cloz-heartbeat", "01-a: in review with no reviewer; launching its review again.").human, false);
	assert.equal(parseCard("cloz-heartbeat", "01-a: decision filed\nSee cloz-decide list.").human, true);
});

const plain = (l: string) => l.replace(/\x1b\[[0-9;]*m/g, "");
test("collapsed: at most 3 full-or-shorter lines with a coloured band; expanded: all the text", () => {
	const text = report("01-a", `STATUS: DONE\nNOTES: ${"long ".repeat(50)}\nEND`);
	const lines = renderCard("cloz-report", text, false, 40);
	assert.equal(lines.length, 3);
	assert.ok(lines.every((l) => visibleWidth(l) <= 40));
	assert.equal(visibleWidth(lines[0]!), 40);
	assert.match(lines[0]!, /^\x1b\[48;5;28;/);
	assert.match(plain(lines[0]!), /✔ DONE · 01-a/);
	assert.match(plain(lines[2]!), /ctrl\+o para ver todo/);
	assert.match(renderCard("cloz-report", text, true, 40).map(plain).join("\n"), /END/);
});
test("routine notices get no band", () => assert.doesNotMatch(renderCard("cloz-queue", "launched", false, 40)[0]!, /48;5/));
test("a DONE that finish.sh left unmerged is not green, and says why", () => {
	for (const why of ["NOT MERGED: the review of 01-a could not be launched; decision filed (cloz-decide list).", "NOT MERGED: 01-a was discarded", "NOT MERGED: newer commits on 01-a stay on its branch."]) {
		const body = `STATUS: DONE\nNOTES: all good\n${why}`;
		assert.deepEqual(card(body), { status: "NOT MERGED", id: "01-a", gist: why, human: true });
		assert.match(renderCard("cloz-report", report("01-a", body), false, 80)[0]!, /48;5;220/);
	}
});
test("a policy BLOCKED shows the policy reason, not the worker's notes", () =>
	assert.equal(card("STATUS: DONE\nNOTES: all good\nSTATUS: BLOCKED (policy: merge conflict (x))").gist, "merge conflict (x)"));
test("any notice that needs the human gets a band", () => {
	const text = "Queue: decision filed for 02-b (cloz-decide list)";
	assert.equal(parseCard("cloz-queue", text).id, "");
	const head = renderCard("cloz-queue", text, false, 40)[0]!;
	assert.match(head, /48;5;220/);
	assert.match(plain(head), /⚠ QUEUE /);
});
