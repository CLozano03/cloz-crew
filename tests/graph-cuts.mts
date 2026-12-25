// The crash bench: the same repo, git commands and fake workers, with each engine of cloz-finish. Every cloz-finish call is killed
// before every single thing it does, then restarted, with the world unchanged or changed in between (the ticket reports FAIL, is
// reports DONE again with new work, is dropped, or is launched again).  Usage: node tests/graph-cuts.mts --help
// Exit 1 unless every cut run (quick mode: a sample) of the graph engine ends as the old engine ends from the same state at the kill; where 01-w does not
// change, it may also end as without a kill (the old engine can lose a killed accept, leave worktrees or ask; the graph recovers).
// It may also leave fewer worktrees of merged work than the old engine.
// Processing one report, no crash (2026-12, 16 cores, median): old engine about 175 ms, graph about 350 ms.
import assert from "node:assert";
import { execFile } from "node:child_process";
import { existsSync, mkdirSync, mkdtempSync, readFileSync, readdirSync, rmSync, utimesSync, writeFileSync, chmodSync } from "node:fs";
import { availableParallelism, tmpdir } from "node:os";
import { join } from "node:path";
import { parseArgs } from "node:util";

const here = import.meta.dirname, S = join(here, "../scripts");
type Kind = "old" | "graph";
// implement -> review -> merge | no review, merges at once | review FAIL -> auto fix -> merge | the fix's review FAILs too -> accept
type Case = "approved" | "direct" | "fix" | "accept";
type Change = "none" | "report" | "again" | "drop" | "relaunch"; // what happens to 01-w between the kill and the restart
interface Crash { call: number; op: number }

const sh = (cmd: string, args: string[], cwd: string, env: NodeJS.ProcessEnv) => new Promise<{ code: number | string; out: string }>((done) =>
	execFile(cmd, args, { cwd, env, encoding: "utf8" }, (e, o, err) => done({ code: e ? (e.signal ?? e.code ?? 1) : 0, out: o + err })));

async function scenario(kind: Kind, kase: Case, crash?: Crash, change?: Change) {
	const T = mkdtempSync(join(tmpdir(), "cuts-")), repo = join(T, "repo"), D = join(T, "home/state"), calls: number[] = [], times: number[] = [];
	const clean = Object.fromEntries(Object.entries(process.env).filter(([k]) => !/^(CLOZ_|HERDR|PI_|NODE_OPTIONS|LANG(CHAIN|SMITH)_)/.test(k)));
	const env: NodeJS.ProcessEnv = { ...clean, HOME: T, PATH: `${T}/bin:${process.env.PATH}`, CLOZ_HOME: `${T}/home`, CLOZ_ORCH_DIR: D, CLOZ_DIR: D,
		CLOZ_JEVOS_CMD: "/bin/true", CLOZ_SPAWN_CMD: `${T}/spawn`, CLOZ_TEST_ENGINE: kind, GIT_AUTHOR_NAME: "t", GIT_AUTHOR_EMAIL: "t@t", GIT_COMMITTER_NAME: "t", GIT_COMMITTER_EMAIL: "t@t" };
	const issues = join(repo, ".scratch/g/issues"), log = join(T, "spawns");
	for (const d of [`${T}/bin`, `${T}/home`, issues, ...["inbox", "panes", "meta", "tickets", "done"].map((x) => join(D, x))]) mkdirSync(d, { recursive: true });
	writeFileSync(log, "");
	writeFileSync(`${T}/spawn`, `#!/bin/sh\necho "$3" >> ${log}; echo p > ${D}/panes/$3\n`); chmodSync(`${T}/spawn`, 0o755);
	writeFileSync(`${T}/bin/herdr`, "#!/bin/sh\nexit 1\n"); chmodSync(`${T}/bin/herdr`, 0o755);
	const git = (...a: string[]) => sh("git", a, repo, env);
	await git("init", "-q", "-b", "develop"); writeFileSync(`${repo}/a`, "a\n"); await git("add", "a"); await git("commit", "-qm", "init");
	writeFileSync(`${issues}/../spec.md`, ""); writeFileSync(`${issues}/../.approved`, "spec\ntickets\n");
	writeFileSync(`${issues}/01-w.md`, "# 01\n**Blocked by:** None\n- [ ] x\n");
	writeFileSync(`${D}/meta/01-w.json`, `{"profile":"${kase === "direct" ? "tidy" : "implement"}","skill":"cloz-implement"}`);

	const report = (id: string, status = "DONE") => writeFileSync(`${D}/inbox/${id}.md`, `STATUS: ${status}\nCHECKS: ok\n`);
	const made: Record<string, string[]> = {}; // worktree id -> the work written in it
	const work = async (id: string) => {
		made[id] = [`${id}.txt`];
		const p = (await sh(`${S}/wt.sh`, ["new", "g", id], repo, env)).out.trim().split("\n").at(-1)!;
		writeFileSync(`${p}/${id}.txt`, `${id}\n`); report(id);
	};
	let killed = false, output = "", state = "";
	const list = (d: string) => (existsSync(d) ? readdirSync(d).sort() : []);
	// what the engines share on disk at the kill: two cuts with the same state must end the same
	const snapshot = async () => JSON.stringify([(await git("ls-tree", "--name-only", "feat/g")).out,
		["done", "wt", "panes", "briefs", "fixof", "fixes"].map((d) => list(join(D, d)).map((f) => (d === "fixes" ? f.replace(/-\d+$/, "") : f))), list(`${T}/home/decisions`).length,
		list(`${D}/review`).map((f) => [f, readFileSync(`${D}/review/${f}`, "utf8").split("\n")[1]]), readFileSync(log, "utf8")]);
	const happen = async () => {
		state = await snapshot();
		if (change === "drop") await sh(`${S}/wt.sh`, ["drop", "01-w", "--force"], repo, env);
		if (change === "relaunch") writeFileSync(`${D}/panes/01-w`, "p");
		if (change !== "report" && change !== "again") return;
		const p = join(D, "wt/01-w"); // gone once merged
		if (change === "again" && existsSync(p)) { writeFileSync(`${p}/again.txt`, "again\n"); made["01-w"].push("again.txt"); }
		report("01-w", change === "again" ? "DONE" : "FAIL");
		utimesSync(`${D}/inbox/01-w.md`, new Date(), new Date(Date.now() + 5000)); // another version: they are whole seconds
		await sh(`${S}/finish.sh`, ["01-w"], repo, env);
	};
	const coordinate = async (args: string[], script = "finish.sh", only = "") => {
		const call = calls.length, count = `${T}/count`;
		rmSync(count, { force: true });
		const t = Date.now();
		const r = await sh(`${S}/${script}`, args, repo, { ...env, NODE_OPTIONS: `--import=${here}/graph-crash.mjs`, CRASH_ONLY: only, CRASH_COUNT: count, CRASH_AT: crash?.call === call ? String(crash.op) : "" });
		times.push(Date.now() - t);
		output += r.out;
		// cloz-decide goes on when the finish it started is killed: the count, written at a normal exit, is then missing
		const cut = r.code === "SIGKILL" || (only !== "" && crash?.call === call && !existsSync(count));
		killed ||= cut;
		calls.push(existsSync(count) ? Number(readFileSync(count, "utf8")) : 0);
		// op = one past the last: not killed, the world changes right after the call ended
		if (change && (cut || (crash?.call === call && crash.op > calls[call]))) await happen();
	};
	const unhandled = () => readdirSync(`${D}/inbox`).filter((f) => f.endsWith(".md")).map((f) => f.slice(0, -3)).filter((id) => !existsSync(`${D}/done/${id}`));
	const spawned = () => readFileSync(log, "utf8").split("\n").filter(Boolean);

	await work("01-w");
	const worked = new Set<string>();
	for (let round = 0; round < 12; round++) {
		const before = JSON.stringify([spawned(), unhandled(), calls.length && output.length]);
		for (const id of unhandled()) if (!killed) await coordinate([id]);
		await sh(`${S}/finish.sh`, ["--orphans"], repo, env);
		if (killed) { killed = false; continue; } // restarted before anybody works
		// a second report gets a second review under the same id: with "again" every launch works, not every id
		for (const [n, id] of spawned().entries()) if (!worked.has(change === "again" ? `${n}` : id)) { // the reviewer approves (in "fix", not the first time), the fix works
			worked.add(change === "again" ? `${n}` : id);
			if (id.endsWith("-review")) report(id, kase === "accept" || (kase === "fix" && id === "01-w-review") ? "FAIL" : "DONE");
			else await work(id);
		}
		if (JSON.stringify([spawned(), unhandled(), calls.length && output.length]) !== before) continue;
		const open = list(`${T}/home/decisions`).find((f) => f.endsWith(".md")); // nothing else moves: the human answers
		if (kase !== "accept" || !open) break;
		await coordinate(["answer", open.slice(0, -3), "accept"], "decide.sh", "--accept");
	}
	const has = async (f: string) => (await git("cat-file", "-e", `feat/g:${f}`)).code === 0;
	const files = (await git("ls-tree", "--name-only", "feat/g")).out.split("\n").filter((f) => f.endsWith(".txt"));
	const merged = await has("01-w.txt");
	const merges = Number((await git("rev-list", "--count", "--merges", "feat/g")).out);
	const left = [...list(`${D}/wt`).filter((f) => f.endsWith(".env")), ...list(`${D}/review`)];
	const asked = output.includes("NOTIFY HUMAN") || (existsSync(`${T}/home/decisions`) && readdirSync(`${T}/home/decisions`).some((f) => f.endsWith(".md")));
	const dup = spawned().length > { approved: 1, direct: 0, fix: 3, accept: 3 }[kase] || list(`${T}/home/decisions/done`).length > 1;
	// what a changed world is compared on
	const outcome = `merges=${merges} spawned=${spawned()} unhandled=${unhandled()} merged=${files} left=${list(`${D}/wt`).filter((f) => f.endsWith(".env"))}/${list(`${D}/review`).map((f) => `${f}:${readFileSync(`${D}/review/${f}`, "utf8").split("\n")[1]}`)} asked=${Boolean(asked)}`;
	const result = dup || merges > 1 ? "DUPLICATED" : asked ? "asks human" : !merged || unhandled().length ? "STUCK" : left.length ? "merged, untidy" : "ok";
	const detail = `spawned=${spawned()} merges=${merges} left=${left}${result === "ok" ? "" : ` last=${output.trim().split("\n").at(-1)?.slice(0, 160)}`}`;
	// a worktree may be gone only if its work is in the feature, or was discarded
	const settled = Object.keys(made).filter((id) => made[id].every((f) => files.includes(f)) || (change === "drop" && id === "01-w"));
	rmSync(T, { recursive: true, force: true });
	return { result, calls, times, detail, state, outcome, settled };
}

const CASES: Case[] = ["approved", "direct", "fix", "accept"], CHANGES: Change[] = ["none", "report", "again", "drop", "relaunch"];
const SAMPLE = 3; // quick mode: 1 in SAMPLE of the graph engine's cuts
const USAGE = `node tests/graph-cuts.mts [--full] [--jobs N] [case [change]]
  case    ${CASES.join(" | ")} (default: all)
  change  ${CHANGES.join(" | ")}: every cut gets this one (default: see below)
  --full  every cut with each of the five changes. Without it the run is quick and only a SAMPLE, not a proof: 1 in ${SAMPLE} of the
          graph engine's cuts, spread over every case and call (the old engine's, the reference: all), ONE change each, the five in turn.
          A change given without --full: every cut, unsampled
  --jobs  scenarios at once (default: all processors, ${availableParallelism()})
One case: node tests/graph-cuts.mts fix     One case and one change: node tests/graph-cuts.mts fix drop`;
const { values: opt, positionals: [onlyCase, onlyChange, ...rest] } = parseArgs({ allowPositionals: true,
	options: { full: { type: "boolean" }, jobs: { type: "string" }, help: { type: "boolean", short: "h" } } });
if (opt.help) { console.log(USAGE); process.exit(); }
const jobs = Number(opt.jobs ?? availableParallelism());
if (rest.length || !(jobs >= 1) || (onlyCase && !CASES.includes(onlyCase as Case)) || (onlyChange && !CHANGES.includes(onlyChange as Change))) { console.error(USAGE); process.exit(2); }
const rotate = !opt.full && !onlyChange;

async function each<T>(todo: T[], label: string, work: (c: T) => Promise<void>) {
	const queue = [...todo];
	await Promise.all(Array.from({ length: jobs }, async () => {
		for (let c; (c = queue.shift());) {
			await work(c);
			if ((todo.length - queue.length) % 100 === 0) console.log(`  ... ${label} ${todo.length - queue.length}/${todo.length}`);
		}
	}));
}
// every operation of every call, plus one past the last
const cuts = (calls: number[]) => calls.flatMap((n, call) => Array.from({ length: n + 1 }, (_, i) => ({ call, op: i + 1 })));

// the same end, but for worktrees of merged or discarded work the old engine leaves behind (graph: --orphans drops them)
const LEFT = /left=([^/ ]*)\//;
function tidier(graph: string, old: string, settled: string[]) {
	const envs = (s: string) => LEFT.exec(s)![1].split(",").filter(Boolean);
	return graph.replace(LEFT, "") === old.replace(LEFT, "") && envs(graph).every((e) => envs(old).includes(e))
		&& envs(old).every((e) => envs(graph).includes(e) || settled.includes(e.replace(/\.env$/, "")));
}
assert(tidier("left=/", "left=01-w.env/", ["01-w"]) && !tidier("left=/", "left=01-w.env/", []), "tidier: a worktree is gone with its work");

let failed = false;
const before: Record<string, Set<string>> = {}; // case/change/state at the kill -> how the old engine ends
type Run = Awaited<ReturnType<typeof scenario>>;
interface Base { kind: Kind; kase: Case; run: Run; of: number; todo: { kind: Kind; kase: Case; crash: Crash; change: Change }[] }
const bases: Base[] = [];
await each((["old", "graph"] as Kind[]).flatMap((kind) => (onlyCase ? [onlyCase as Case] : CASES).map((kase) => ({ kind, kase }))), "no crash", async ({ kind, kase }) => {
	const runs: Run[] = [];
	for (let i = 0; i < (opt.full ? 5 : 1); i++) runs.push(await scenario(kind, kase)); // --full: five, for the timing
	const run = runs[0], ms = runs.flatMap((r) => r.times).sort((a, b) => a - b);
	console.log(`${kind}/${kase}: no crash -> ${run.result}; per report (median of ${ms.length}, ${jobs} jobs) ${ms[ms.length >> 1]} ms; operations per call ${run.calls}  ${run.detail}`);
	const all = run.result === "ok" ? cuts(run.calls) : [];
	failed ||= run.result !== "ok";
	bases.push({ kind, kase, run, of: all.length * (rotate || onlyChange ? 1 : CHANGES.length),
		todo: rotate ? all.filter((_, i) => kind === "old" || i % SAMPLE === 0).map((crash, i) => ({ kind, kase, crash, change: CHANGES[i % CHANGES.length] }))
		: (onlyChange ? [onlyChange as Change] : CHANGES).flatMap((change) => all.map((crash) => ({ kind, kase, crash, change }))) });
});
const total = bases.reduce((n, b) => n + b.todo.length, 0);
const sample = rotate ? `QUICK SAMPLE: ${total} of ${bases.reduce((n, b) => n + b.of, 0)} cuts (1 in ${SAMPLE} of the graph engine's, one change each); --full does every cut with all five changes` : "";
console.log(`\n${sample || `${total} cuts to do`}, ${jobs} at once`);

const states: Record<string, Crash[]> = {}; // case/state at the kill -> the old engine's cuts that end there
const bad: Record<string, string[]> = {}, tally: Record<string, Record<string, number>> = {};
let extra = 0;
for (const kind of ["old", "graph"] as Kind[]) await each(bases.filter((b) => b.kind === kind).flatMap((b) => b.todo), kind, async ({ kase, crash, change }) => {
	const r = await scenario(kind, kase, crash, change), key = `${kase}/${change}/${r.state}`, group = `${kind}/${kase}/${change}`;
	const t = (tally[group] ??= {});
	t[r.result] = (t[r.result] ?? 0) + 1;
	if (kind === "old") {
		(states[`${kase}/${r.state}`] ??= []).push(crash);
		(before[key] ??= new Set()).add(r.outcome);
		return;
	}
	const base = bases.find((b) => b.kind === kind && b.kase === kase)!.run;
	const fine = () => before[key]?.has(r.outcome) || ((change === "none" || change === "relaunch") && r.outcome === base.outcome) || [...(before[key] ?? [])].some((o) => tidier(r.outcome, o, r.settled));
	// one change per cut: the old engine may not have had this one at this state yet, so it gets it before the verdict
	for (const c of rotate ? (states[`${kase}/${r.state}`] ?? []) : []) {
		if (fine()) break;
		extra++;
		(before[key] ??= new Set()).add((await scenario("old", kase, c, change)).outcome);
	}
	if (!fine()) (bad[group] ??= []).push(`  call ${crash.call} op ${crash.op}: ${r.outcome}  old: ${[...(before[key] ?? ["never in this state"])].join(" | ")}  at the kill: ${r.state}`);
});
console.log("");
for (const { kind, kase } of bases.toSorted((a, b) => (a.kind === b.kind ? CASES.indexOf(a.kase) - CASES.indexOf(b.kase) : a.kind === "old" ? -1 : 1)))
	for (const change of CHANGES) {
		const group = `${kind}/${kase}/${change}`, t = tally[group], wrong = bad[group] ?? [];
		if (!t) continue;
		console.log(`${group}: ${Object.values(t).reduce((a, b) => a + b)} cuts -> ${JSON.stringify(t)}${kind === "graph" ? `, ${wrong.length} end unlike the old engine` : ""}`);
		if (wrong.length) console.log(wrong.sort().join("\n"));
		failed ||= wrong.length > 0;
	}
if (extra) console.log(`${extra} more old-engine cuts run to judge the graph's`);
if (sample) console.log(sample);
process.exitCode = failed ? 1 : 0;
