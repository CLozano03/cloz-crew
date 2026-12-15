import { test } from "node:test";
import assert from "node:assert/strict";
import { mkdtempSync, mkdirSync, symlinkSync, realpathSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { isSafeRemoval } from "../lib/safe-rm.ts";

const cwd = realpathSync(mkdtempSync(join(tmpdir(), "saferm-")));
mkdirSync(join(cwd, "src"));
symlinkSync("/etc", join(cwd, "evil"));
const outside = realpathSync(mkdtempSync(join(tmpdir(), "saferm-out-")));
const safe = (cmd: string, env = {}) => isSafeRemoval(cmd, cwd, env);
// cwd lives under /tmp here, so use an empty root list to test "outside" cases.
const noTmp = { CLOZ_RM_SAFE: "node_modules" };

test("targets inside cwd, /tmp, node_modules, dist, build skip confirmation", () => {
	for (const c of ["rm -rf src", "rm -rf ./src/x dist build", "rm -rf /tmp/foo", `rm -rf ${cwd}/src`, "rm -rf node_modules"]) assert.ok(safe(c), c);
	assert.ok(safe("rm -rf /home/u/other/dist", { CLOZ_RM_SAFE: "dist" }));
});
test("one unsafe target, $HOME, / or cwd itself still asks", () => {
	for (const c of ["rm -rf src /etc/x", "rm -rf ~", "rm -rf /", "rm -rf $HOME/x", "rm -rf .", "rm -rf ..", `rm -rf ${cwd}`, "rm -rf /home/u/proj"]) assert.ok(!safe(c, noTmp), c);
});
test("`..` that escapes still asks, `..` that stays inside does not", () => {
	assert.ok(!safe(`rm -rf src/../../x`, noTmp));
	assert.ok(!safe(`rm -rf ${outside}/../x`, noTmp));
	assert.ok(safe("rm -rf src/../dist"));
});
test("symlinks pointing outside still ask", () => {
	assert.ok(!safe("rm -rf evil/passwd", noTmp));
	assert.ok(!safe("rm -rf evil", noTmp));
});
test("globs, expansions, chaining and other commands still ask", () => {
	for (const c of ["rm -rf src/*", "rm -rf $X", "rm -rf `pwd`", "rm -rf src; rm -rf /etc", "rm -rf src && find . -delete", "rm -rf src | cat", "git push --force", "rm -rf"]) assert.ok(!safe(c, noTmp), c);
});
test("list is configurable", () => {
	assert.ok(!safe("rm -rf /var/cache/x", noTmp));
	assert.ok(safe("rm -rf /var/cache/x", { CLOZ_RM_SAFE: "/var/cache" }));
});
