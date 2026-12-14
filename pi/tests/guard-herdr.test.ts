import { test } from "node:test";
import assert from "node:assert/strict";
import { HERDR_LAUNCH } from "../extensions/guard.ts";

test("raw herdr launch verbs are matched", () => {
	for (const c of ["herdr agent start x --kind pi", "cd a && herdr pane split p", "herdr tab create --label x", "herdr pane run p 'ls'"]) assert.ok(HERDR_LAUNCH.test(c), c);
});
test("cloz-spawn and read-only herdr pass", () => {
	for (const c of ["cloz-spawn implement tdd t1 x.md", "herdr agent read w --lines 30", "herdr tab list", "herdr agent prompt w hi"]) assert.ok(!HERDR_LAUNCH.test(c), c);
});
