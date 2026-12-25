import assert from "node:assert/strict";
import { test } from "node:test";
import { holdSpaceDetector } from "../voice/src/hold-space.ts";

test("holding space starts once; typing does not", () => {
	let t = 0, started = 0;
	const press = holdSpaceDetector(() => started++, () => t);
	for (let i = 0; i < 40; i++, t += 200) assert.equal(press(" "), undefined);
	assert.equal(started, 0);
	for (let i = 0; i < 40; i++, t += 33) press(" ");
	assert.equal(started, 1);
});
