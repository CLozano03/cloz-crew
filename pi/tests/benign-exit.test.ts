import { test } from "node:test";
import assert from "node:assert/strict";
import { exitCodeOf, isBenignExit } from "../lib/benign-exit.ts";

test("exit 1 from answer-style commands is benign", () => {
	for (const c of ["diff a b", "cd x && diff -q a b", "cat f | grep -n foo", "git check-ignore -v x", "git diff --quiet", "FOO=1 rg x", "test -f x", "ls x; [ -d y ]"])
		assert.equal(isBenignExit(c, 1), true, c);
});
test("other commands and other codes stay errors", () => {
	for (const [c, n] of [["npm test", 1], ["diff a b", 2], ["grep x f", 2], ["git commit", 1], ["ls nope", 1], ["diff a b || false", 1]] as const)
		assert.equal(isBenignExit(c, n), false, c);
});
test("exitCodeOf reads pi's trailer", () => {
	assert.equal(exitCodeOf("out\n\nCommand exited with code 1"), 1);
	assert.equal(exitCodeOf("fine"), undefined);
});
