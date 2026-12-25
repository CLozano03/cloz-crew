import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { existsSync, mkdirSync, mkdtempSync, readFileSync, renameSync, rmSync, statSync, utimesSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { test } from "node:test";
import { visibleWidth } from "@earendil-works/pi-tui";
import changes from "../extensions/changes.ts";
import { ChangesPanel } from "../lib/changes-panel.ts";
import { DIFF_MAX_BYTES, loadChanges, loadDiff, type FileChange, type Worktree } from "../lib/changes.ts";

const git = (cwd: string, ...args: string[]) => execFileSync("git", ["-c", "user.name=t", "-c", "user.email=t@t", ...args], { cwd, encoding: "utf8" });
const write = (root: string, name: string, body: string | Buffer) => writeFileSync(join(root, name), body);
const commit = (cwd: string, msg: string) => { git(cwd, "add", "-A"); git(cwd, "commit", "-qm", msg); };

/** Main checkout on `develop` plus a worker worktree with one commit over its base. */
function repo() {
	const dir = mkdtempSync(join(tmpdir(), "changes-"));
	const main = join(dir, "main"), worker = join(dir, "worker");
	mkdirSync(main);
	git(main, "init", "-q", "-b", "develop");
	for (const n of ["mod.txt", "gone.txt", "old name.txt", "same.txt"]) write(main, n, `${n}\nsecond\nthird\n`);
	commit(main, "init");
	git(main, "worktree", "add", "-q", "-b", "work", worker);
	write(worker, "committed.txt", "from the worker\n");
	commit(worker, "work");
	write(main, "mod.txt", "changed\n");
	rmSync(join(main, "gone.txt"));
	git(main, "mv", "old name.txt", 'new "ñ" name.txt');
	write(main, "added.txt", "added\n");
	git(main, "add", "added.txt");
	write(main, "sin añadir.txt", "untracked\n");
	return { dir, main, worker };
}

const listed = (w: Worktree) => w.files.map((f) => `${f.status} ${f.path}`).sort();
const find = (w: Worktree, path: string): FileChange => w.files.find((f) => f.path === path)!;

test("every kind of change, grouped by worktree, including commits over the base", async () => {
	const { main, worker } = repo();
	const trees = (await loadChanges(worker))!;
	assert.deepEqual(trees.map((t) => [t.root, t.branch]), [[main, "develop"], [worker, "work"]]);
	assert.deepEqual(listed(trees[0]!), ["A added.txt", "D gone.txt", "M mod.txt", 'R new "ñ" name.txt', "U sin añadir.txt"]);
	assert.deepEqual(listed(trees[1]!), ["A committed.txt"]);
	assert.match((await loadDiff(trees[0]!, find(trees[0]!, "mod.txt"))).text, /^\+changed$/m);
	assert.match((await loadDiff(trees[0]!, find(trees[0]!, "sin añadir.txt"))).text, /^\+untracked$/m);
	assert.match((await loadDiff(trees[1]!, find(trees[1]!, "committed.txt"))).text, /^\+from the worker$/m);
	assert.match((await loadDiff(trees[0]!, find(trees[0]!, 'new "ñ" name.txt'))).note!, /No content changes/);
});

test("the base recorded by cloz-wt wins over the merge-base", async () => {
	const { worker } = repo();
	write(worker, "later.txt", "x\n");
	commit(worker, "later");
	write(join(worker, ".."), "worker.env", `feature=f\nbase=${git(worker, "rev-parse", "HEAD~1").trim()}\n`);
	assert.deepEqual(listed((await loadChanges(worker))![1]!), ["A later.txt"]);
});

test("committed then edited, renamed or deleted in the worktree is one net entry", async () => {
	const { worker } = repo();
	git(worker, "mv", "mod.txt", "moved.txt");
	commit(worker, "mv");
	write(worker, "moved.txt", "mod.txt\nsecond\nthird\nfourth\n");
	rmSync(join(worker, "committed.txt"));
	assert.deepEqual(listed((await loadChanges(worker))![1]!), ["R moved.txt"]);
});

test("net state against the base: a staged re-add is M, a revert is not listed", async () => {
	const { worker } = repo();
	git(worker, "rm", "-q", "mod.txt", "gone.txt");
	write(worker, "same.txt", "edited\n");
	commit(worker, "rm and edit");
	write(worker, "mod.txt", "a2\n"); // re-added with new content
	write(worker, "same.txt", "same.txt\nsecond\nthird\n"); // reverted, unstaged
	git(worker, "add", "mod.txt");
	write(worker, "gone.txt", "gone.txt\nsecond\nthird\n"); // re-added as it was, then dropped again
	git(worker, "add", "gone.txt");
	rmSync(join(worker, "gone.txt"));
	assert.deepEqual(listed((await loadChanges(worker))![1]!), ["A committed.txt", "D gone.txt", "M mod.txt"]);
});

test("binary and oversized diffs show a note", async () => {
	const { main } = repo();
	write(main, "bin", Buffer.from([0, 1, 2]));
	write(main, "big", "x\n".repeat(DIFF_MAX_BYTES));
	write(main, "same.txt", "y\n".repeat(DIFF_MAX_BYTES));
	write(main, "tracked.bin", Buffer.from([0, 1]));
	git(main, "add", "tracked.bin");
	const tree = (await loadChanges(main))![0]!;
	for (const [name, note] of [["bin", /Binary/], ["tracked.bin", /Binary/], ["big", /too large/], ["same.txt", /too large/]] as const)
		assert.match((await loadDiff(tree, find(tree, name))).note!, note, name);
});

test("read-only: index and status untouched, no external diff or textconv runs", async () => {
	const { dir, main, worker } = repo();
	const marker = join(dir, "ran");
	const prog = join(dir, "prog.sh");
	writeFileSync(prog, `#!/bin/sh\ntouch '${marker}'\n`, { mode: 0o755 });
	git(main, "config", "diff.external", prog);
	git(main, "config", "diff.x.textconv", prog);
	git(main, "config", "diff.x.command", prog);
	git(main, "config", "core.fsmonitor", prog);
	write(main, ".git/info/attributes", "*.txt diff=x\n");
	utimesSync(join(main, "same.txt"), new Date(0), new Date(0)); // stat-dirty: a plain status would rewrite the index
	const state = () => [main, worker].map((root) => {
		const index = git(root, "rev-parse", "--path-format=absolute", "--git-path", "index").trim();
		return [readFileSync(index).toString("base64"), statSync(index).mtimeMs, git(root, "--no-optional-locks", "-c", "core.fsmonitor=false", "status", "--porcelain")];
	});
	const before = state();
	const trees = (await loadChanges(main))!;
	assert.ok(!trees[0]!.files.some((f) => f.path === "same.txt"), "stat-only is not a change");
	for (const tree of trees) for (const file of tree.files) await loadDiff(tree, file);
	assert.deepEqual(state(), before);
	assert.equal(existsSync(marker), false);
});

test("a deleted or broken worktree shows a note and the rest load", async () => {
	const { dir, main, worker } = repo();
	const broken = join(dir, "broken");
	git(main, "worktree", "add", "-q", "-b", "broken", broken);
	write(broken, ".git", "gitdir: /nowhere\n");
	renameSync(worker, join(dir, "elsewhere"));
	const trees = (await loadChanges(main))!;
	assert.equal(trees.length, 3);
	assert.equal(trees[0]!.files.length, 5);
	assert.match(trees.find((t) => t.root === worker)!.note!, /missing/);
	assert.match(trees.find((t) => t.root === broken)!.note!, /git failed/);
});

test("no repository, and no changes", async () => {
	const dir = mkdtempSync(join(tmpdir(), "changes-none-"));
	assert.equal(await loadChanges(dir), undefined);
	git(dir, "init", "-q", "-b", "main");
	write(dir, "a", "a\n");
	commit(dir, "a");
	assert.deepEqual(await loadChanges(dir), []);
});

const settle = () => new Promise((r) => setTimeout(r, 200));

function panel(rows = 20) {
	const opened: string[] = [];
	let closed = false;
	const p = new ChangesPanel({ fg: (_r, t) => t, rows: () => rows, load: loadDiff, open: (_t, f) => { opened.push(f.path); return undefined; }, close: () => { closed = true; }, requestRender: () => {} });
	return { p, opened, closed: () => closed, screen: (w = 100) => p.render(w).join("\n") };
}

test("panel: keys move, scroll, open and close; footer shows them", async () => {
	const { main } = repo();
	write(main, "added.txt", Array.from({ length: 60 }, (_, i) => `row${i}`).join("\n"));
	const { p, opened, closed, screen } = panel();
	assert.match(screen(), /Loading/);
	p.set(await loadChanges(main));
	await settle();
	for (const hint of [/j\/k file/, /ctrl\+j\/k scroll/, /o open in editor/, /esc close/]) assert.match(screen(), hint);
	assert.equal(p.render(100).length, 20);
	assert.match(screen(), /\+row0\b/);
	p.handleInput("\n"); // ctrl+j
	assert.doesNotMatch(screen(), /\+row0\b/);
	p.handleInput("\x0b"); // ctrl+k
	assert.match(screen(), /\+row0\b/);
	p.handleInput("j"); p.handleInput("o"); p.handleInput("k"); p.handleInput("o");
	assert.deepEqual(opened, ["gone.txt", "added.txt"]);
	p.handleInput("\x1b");
	assert.equal(closed(), true);
});

test("panel: escapes in names and content are neutralised, and no row overflows", async () => {
	const { main } = repo();
	const evil = "a\x1b]0;pwn\x07\x1b[2J\nb \u202e.txt";
	write(main, evil, "x\x1b[31mred\x1b]52;c;aGk=\x07\r\u009b2J\tend 漢字漢字漢字漢字漢字漢字漢字漢字漢字漢字漢字漢字\n");
	const { p, screen } = panel(12);
	p.set(await loadChanges(main));
	for (let i = 0; i < 10; i++) {
		await settle();
		assert.doesNotMatch(screen().replaceAll("\x1b[0m", ""), /[\x00-\x09\x0b-\x1f\x7f-\x9f\u202e]/);
		for (const w of [1, 10, 30, 60, 200]) for (const row of p.render(w)) assert.ok(visibleWidth(row) <= w, `${w}: ${row}`);
		p.handleInput("j");
	}
});

test("panel: clear message without a repository or changes; a broken worktree is noted", () => {
	const { p, screen } = panel();
	p.set(undefined);
	assert.match(screen(), /Not a git repository/);
	p.set([]);
	assert.match(screen(), /No changes/);
	p.set([{ root: "/r/dead", branch: "b", base: "HEAD", files: [], note: "folder is missing" }]);
	assert.match(screen(), /dead[\s\S]*folder is missing/);
});

test("Alt+G opens a full-screen overlay", async () => {
	const shortcuts: Record<string, any> = {};
	changes({ registerShortcut: (key: string, o: any) => { shortcuts[key] = o; } } as any);
	let options: any;
	await shortcuts["alt+g"].handler({ hasUI: true, cwd: "/", ui: { custom: async (_f: unknown, o: unknown) => { options = o; } } });
	assert.equal(options.overlay, true);
	assert.equal(options.overlayOptions.width, "100%");
});
