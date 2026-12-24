// The crash bench: the same repo, git commands and fake workers, with each engine of cloz-finish. Every cloz-finish call is killed
// before every single thing it does, then restarted, and the end result must be the same.  node tests/graph-cuts.mts [old|graph] [jobs]
// Exit 1 unless every cut of the graph engine ends ok (the old one is shown to compare). Under 1 min with 16 jobs.
// Processing one report, no crash (2026-12, 16 cores, median): old engine about 270 ms, graph about 600 ms.
import { execFile } from "node:child_process";
import { existsSync, mkdirSync, mkdtempSync, readFileSync, readdirSync, rmSync, writeFileSync, chmodSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";

const here = import.meta.dirname, S = join(here, "../scripts");
type Kind = "old" | "graph";
type Case = "approved" | "direct"; // implement -> review -> merge | a profile without review merges at once
interface Crash { call: number; op: number }

const sh = (cmd: string, args: string[], cwd: string, env: NodeJS.ProcessEnv) => new Promise<{ code: number | string; out: string }>((done) =>
	execFile(cmd, args, { cwd, env, encoding: "utf8" }, (e, o, err) => done({ code: e ? (e.signal ?? e.code ?? 1) : 0, out: o + err })));

async function scenario(kind: Kind, kase: Case, crash?: Crash) {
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

	const report = (id: string) => writeFileSync(`${D}/inbox/${id}.md`, "STATUS: DONE\nCHECKS: ok\n");
	const work = async (id: string) => {
		const p = (await sh(`${S}/wt.sh`, ["new", "g", id], repo, env)).out.trim().split("\n").at(-1)!;
		writeFileSync(`${p}/${id}.txt`, `${id}\n`); report(id);
	};
	let killed = false, output = "";
	const coordinate = async (args: string[]) => {
		const call = calls.length, count = `${T}/count`;
		rmSync(count, { force: true });
		const t = Date.now();
		const r = await sh(`${S}/finish.sh`, args, repo, { ...env, NODE_OPTIONS: `--import=${here}/graph-crash.mjs`, CRASH_COUNT: count, CRASH_AT: crash?.call === call ? String(crash.op) : "" });
		times.push(Date.now() - t);
		output += r.out;
		killed ||= r.code === "SIGKILL";
		calls.push(existsSync(count) ? Number(readFileSync(count, "utf8")) : 0);
	};
	const unhandled = () => readdirSync(`${D}/inbox`).filter((f) => f.endsWith(".md")).map((f) => f.slice(0, -3)).filter((id) => !existsSync(`${D}/done/${id}`));
	const spawned = () => readFileSync(log, "utf8").split("\n").filter(Boolean);

	await work("01-w");
	const worked = new Set<string>();
	for (let round = 0; round < 8; round++) {
		const before = JSON.stringify([spawned(), unhandled(), calls.length && output.length]);
		for (const id of unhandled()) if (!killed) await coordinate([id]);
		await sh(`${S}/finish.sh`, ["--orphans"], repo, env);
		if (killed) { killed = false; continue; } // restarted before anybody works
		for (const id of new Set(spawned())) if (!worked.has(id)) { worked.add(id); report(id); } // the reviewer approves
		if (JSON.stringify([spawned(), unhandled(), calls.length && output.length]) === before) break;
	}
	const has = async (f: string) => (await git("cat-file", "-e", `feat/g:${f}`)).code === 0;
	const merged = await has("01-w.txt");
	const merges = Number((await git("rev-list", "--count", "--merges", "feat/g")).out);
	const left = [...readdirSync(`${D}/wt`).filter((f) => f.endsWith(".env")), ...(existsSync(`${D}/review`) ? readdirSync(`${D}/review`) : [])];
	const asked = output.includes("NOTIFY HUMAN") || (existsSync(`${T}/home/decisions`) && readdirSync(`${T}/home/decisions`).some((f) => f.endsWith(".md")));
	const dup = spawned().length > (kase === "direct" ? 0 : 1);
	const result = dup || merges > 1 ? "DUPLICATED" : asked ? "asks human" : !merged || unhandled().length ? "STUCK" : left.length ? "merged, untidy" : "ok";
	const detail = `spawned=${spawned()} merges=${merges} left=${left}${result === "ok" ? "" : ` last=${output.trim().split("\n").at(-1)?.slice(0, 160)}`}`;
	rmSync(T, { recursive: true, force: true });
	return { result, calls, times, detail };
}

const [only = "all", jobs = "8"] = process.argv.slice(2);
let failed = false;
for (const kind of (["old", "graph"] as Kind[]).filter((k) => only === "all" || k === only)) for (const kase of ["approved", "direct"] as Case[]) {
	const runs = [];
	for (let i = 0; i < 5; i++) runs.push(await scenario(kind, kase)); // one at a time, for the timing
	const base = runs[0], ms = runs.flatMap((r) => r.times).sort((a, b) => a - b);
	console.log(`\n${kind}/${kase}: no crash -> ${base.result}; per report (median of ${ms.length}) ${ms[ms.length >> 1]} ms; operations per call ${base.calls}  ${base.detail}`);
	if (base.result !== "ok") { failed = true; continue; }
	const todo = base.calls.flatMap((n, call) => Array.from({ length: n }, (_, i) => ({ call, op: i + 1 }))), total = todo.length;
	const tally: Record<string, number> = {}, bad: string[] = [];
	await Promise.all(Array.from({ length: Number(jobs) }, async () => {
		for (let c; (c = todo.shift());) {
			const r = await scenario(kind, kase, c);
			tally[r.result] = (tally[r.result] ?? 0) + 1;
			if (r.result !== "ok") bad.push(`  call ${c.call} op ${c.op}: ${r.result}  ${r.detail}`);
			if ((total - todo.length) % 40 === 0) console.log(`  ... ${total - todo.length}/${total}`);
		}
	}));
	console.log(`${kind}/${kase}: killed at ${total} points -> ${JSON.stringify(tally)}`);
	if (bad.length) console.log(bad.sort().join("\n"));
	failed ||= kind === "graph" && bad.length > 0;
}
process.exitCode = failed ? 1 : 0;
