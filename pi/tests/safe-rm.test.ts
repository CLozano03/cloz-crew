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

// Compound commands. Each row: [passes, closest form that must still ask].
const pairs: Record<string, [string, string]> = {
	"&&, ;, | and newlines": ["cd x && make; rm -rf /tmp/a | cat\nrm -f /var/tmp/b /dev/shm/c", "cd x && make; rm -rf /tmp/a | cat\nrm -f notes.txt"],
	"redirections": ["rm -rf /tmp/a 2>/dev/null; echo ok 2>&1", "rm -rf /tmp/a > log; echo"],
	"regenerable names": ["cd web && rm -rf node_modules ./dist a/.vite .cache coverage __pycache__ test-results playwright-report build", "cd web && rm -rf node_modules src"],
	"project file, even inside cwd": ["ls && rm -rf dist", "ls && rm -rf src"],
	"mktemp variable": ['D=$(mktemp -d); cp a "$D"; rm -rf "$D"', 'D=$(mktemp -d -p .); cp a "$D"; rm -rf "$D"'],
	"quoted mktemp and suffix": ['D="$(mktemp -d)" && touch $D/x && rm -rf ${D}/x "$D"/y', 'D="$(mktemp -d)" && rm -rf "${D%/x}"'],
	"literal temp variable": ['D=/tmp/w\nrm -rf "$D"', 'D=/home/u/w\nrm -rf "$D"'],
	"unassigned": ["D=/tmp/w; rm -rf $D", "E=/tmp/w; rm -rf $D"],
	"reassigned": ["D=/tmp/w; D=$(mktemp); rm -f $D", "D=/tmp/w; D=$(pwd); rm -rf $D"],
	"assigned by read/for": ['D=/tmp/w; rm -rf "$D/x"', 'D=/tmp/w; read D; rm -rf "$D/x"'],
	"assigned by for": ['f=/tmp/w; for x in a; do rm -f "$f"; done', 'f=/tmp/w; for f in *; do rm -f "$f"; done'],
	"conditional assignment": ['D=/tmp/w; true && rm -rf "$D/x"', 'true && D=/tmp/w; rm -rf "$D/x"'],
	"assignment in a block": ['D=/tmp/w; if true; then rm -rf "$D/x"; fi', 'if true; then :; D=/tmp/w; fi; rm -rf "$D/x"'],
	"assignment in a loop": ['D=/tmp/w; while false; do :; done; rm -rf "$D/x"', 'while false; do :; D=/tmp/w; done; rm -rf "$D/x"'],
	"assignment in a function": ['D=/tmp/w; f() { :; }; rm -rf "$D/x"', 'f() { :; D=/tmp/w; }; rm -rf "$D/x"'],
	"subshell assignment": ['D=/tmp/w; (true); rm -rf "$D/x"', '(true; D=/tmp/w; true); rm -rf "$D/x"'],
	"assignment in a comment": ['# note\nD=/tmp/w\nrm -rf "$D/x"', '# note; D=/tmp/w\nrm -rf "$D/x"'],
	"sourced file": ['. ./e; rm -rf /tmp/a', 'D=/tmp/w; . ./e; rm -rf "$D"'],
	"source": ['source e; rm -rf /tmp/a', 'D=/tmp/w; source e; rm -rf "$D"'],
	"heredoc opener in quotes": ["cat <<E\n'\nE\nrm -rf /tmp/a", "D=/tmp/w; echo '<<E'\nD=$PWD\nE\nrm -rf \"$D\""],
	"heredoc opener in a comment": ["# note\ncat <<E\nx\nE\nrm -rf /tmp/a", "# <<E\nfind . -delete\nE\nrm -rf /tmp/a"],
	"creates links": ["cp a b; rm -rf /tmp/a/x", "ln -s /home/u/p /tmp/a; rm -rf /tmp/a/x"],
	"copies links": ["cp -r a b; rm -rf /tmp/a", "cp -rs a b; rm -rf /tmp/a"],
	"moves files": ["ls; rm -rf /tmp/p", "mv /home/u/p /tmp/p; rm -rf /tmp/p"],
	"cd not literal": ["cd web && rm -rf dist", 'cd "$X" && rm -rf dist'],
	"cd in a condition": ["cd web; rm -rf dist", 'if cd "$X"; then rm -rf dist; fi'],
	"source in a condition": ['D=/tmp/w; if true; then rm -rf "$D"; fi', 'D=/tmp/w; if . ./e; then rm -rf "$D"; fi'],
	"cd home": ["cd web; rm -rf dist", "cd; rm -rf dist"],
	"..": ["echo; rm -rf /tmp/a/b", "echo; rm -rf /tmp/a/../b"],
	"glob": ["echo; rm -rf /tmp/a/* /tmp/run-*", "echo; rm -rf dist/*"],
	"everything in a temp root": ["echo; rm -rf /tmp/ab*", "echo; rm -rf /tmp/*"],
	"temp root itself": ["echo; rm -rf /tmp/a", "echo; rm -rf /tmp/"],
	"$HOME and ~": ["echo; rm -rf /tmp/a", "echo; rm -rf $HOME/dist"],
	"~": ["echo; rm -rf /tmp/a", "echo; rm -rf ~/dist"],
	"eval": ["echo; rm -rf /tmp/a", 'eval "$x"; rm -rf /tmp/a'],
	"sh -c": ["bash t.sh; rm -rf /tmp/a", 'sh -c "$x"; rm -rf /tmp/a'],
	"shell reading stdin": ["bash t.sh; rm -rf /tmp/a", "cat f | bash; rm -rf /tmp/a"],
	"xargs": ["ls; rm -rf /tmp/a", "ls | xargs rm; rm -rf /tmp/a"],
	"find -delete": ["find . ; rm -rf /tmp/a", "find . -delete; rm -rf /tmp/a"],
	"git": ["git status; rm -rf /tmp/a", "git reset --hard; rm -rf /tmp/a"],
	"git on the next line": ["rm -rf dist", "rm -rf dist\ngit reset"],
	"database": ['psql -c "select 1"; rm -rf /tmp/a', 'psql -c "drop table t"; rm -rf /tmp/a'],
	"hidden rm": ["echo hi; rm -rf /tmp/a", 'echo "$(rm -rf src)"; rm -rf /tmp/a'],
	"rm in a heredoc": ["cat <<E\nhi\nE\nrm -rf /tmp/a", "bash <<E\nrm -rf src\nE\nrm -rf /tmp/a"],
	"heredoc body is data": ["cat > f <<'E'\nit's\nE\nrm -rf /tmp/a", "cat > f <<'E'\nit's\nE\nrm -rf src"],
	"unbalanced quote": ["echo 'a'; rm -rf /tmp/a", "echo 'a; rm -rf /tmp/a"],
};
for (const [name, [ok, ask]] of Object.entries(pairs)) {
	test(`compound: ${name}`, () => {
		assert.ok(safe(ok), ok);
		assert.ok(!safe(ask), ask);
	});
}
test("compound: relative target is not safe because cwd is temporary", () => {
	assert.ok(!safe("cd /home/u/p && rm -rf src"));
	assert.ok(safe("cd /home/u/p && rm -rf dist"));
});
test("compound: symlink leading outside asks", () => {
	symlinkSync("/etc", join(outside, "etc"));
	assert.ok(safe(`echo; rm -rf ${outside}/x`));
	assert.ok(!safe(`echo; rm -rf ${outside}/etc/passwd`));
});
test("compound: CLOZ_RM_SAFE replaces the default", () => {
	assert.ok(!safe("echo; rm -rf /tmp/a", noTmp));
	assert.ok(safe("echo; rm -rf node_modules", noTmp));
});
test("a variable already in the environment is never a safe target", () => {
	for (const c of ['D=/tmp/w; rm -rf "$D"', 'D=/tmp/w; rm -rf "$D/x"']) {
		assert.ok(safe(c), c);
		assert.ok(!safe(c, { D: "/home/u" }), c);
	}
});
test("compound: after a cd, links in a relative target are followed", () => {
	mkdirSync(join(outside, "p"));
	symlinkSync("/etc", join(outside, "p", "build"));
	assert.ok(safe(`cd ${outside}/p && rm -rf dist`));
	assert.ok(!safe(`cd ${outside}/p && rm -rf build/x`));
	assert.ok(!safe(`cd ${outside} && cd p && rm -rf build/x`));
});
test(".cache directly under home asks, inside a project it does not", () => {
	const env = { HOME: "/home/u" };
	for (const c of ["rm -rf /home/u/.cache", "rm -rf /home/u/.cache/models", "echo; rm -rf /home/u/.cache/models", "cd /home/u && rm -rf .cache"]) assert.ok(!safe(c, env), c);
	for (const c of ["rm -rf /home/u/p/.cache", "echo; rm -rf /home/u/p/.cache", "cd /home/u/p && rm -rf .cache"]) assert.ok(safe(c, env), c);
	assert.ok(!isSafeRemoval("rm -rf .cache", "/home/u", env));
});
