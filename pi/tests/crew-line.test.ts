import { test } from "node:test";
import assert from "node:assert/strict";
import { crewLine } from "../lib/crew-line.ts";

const now = Date.parse("2026-12-20T12:00:00Z");
test("nothing running, nothing to see: no line", () => {
	assert.equal(crewLine({ workers: { completed: 9 }, attention: [], stale: [] }, now), null);
	assert.equal(crewLine(undefined, now), null);
});
test("running only is not urgent", () => assert.deepEqual(crewLine({ workers: { running: 2 } }, now), { text: "crew ▶2", urgent: false }));
test("recent failures and stalled workers count; old failures do not", () => {
	const o = { workers: { running: 1 }, attention: [{ last_event_at: "2026-12-20T11:30:00Z" }, { last_event_at: "2026-12-18T11:30:00Z" }], stale: [{}] };
	assert.deepEqual(crewLine(o, now), { text: "crew ▶1 !2", urgent: true });
});
