// Same repo, same git commands, same fake workers; two coordinators: cloz's finish.sh and flow.mts. Each is killed before every
// single thing it does, then restarted, and the end result is checked.  node compare.mts [cloz|graph] [jobs]
import { execFile } from "node:child_process";
import { existsSync, mkdirSync, mkdtempSync, readFileSync, readdirSync, rmSync, writeFileSync, chmodSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";

const here = import.meta.dirname, S = join(here, "../../scripts");
type Kind = "cloz" | "graph";
type Case = "fixed" | "asks"; // the fix passes its review | it fails too, and the human accepts
interface Crash { call: number; op: number }

const sh = (cmd: string, args: string[], cwd: string, env: NodeJS.ProcessEnv) => new Promise<{ code: number | string; out: string }>((done) =>
	execFile(cmd, args, { cwd, env, encoding: "utf8" }, (e, o, err) => done({ code: e ? (e.signal ?? e.code ?? 1) : 0, out: o + err })));

async function scenario(kind: Kind, kase: Case, crash?: Crash) {
	const T = mkdtempSync(join(tmpdir(), "spike-")), repo = join(T, "repo"), D = join(T, "home/state"), calls: number[] = [];
	const clean = Object.fromEntries(Object.entries(process.env).filter(([k]) => !/^(CLOZ_|HERDR|PI_|NODE_OPTIONS)/.test(k)));
	const env: NodeJS.ProcessEnv = { ...clean, HOME: T, PATH: `${T}/bin:${process.env.PATH}`, CLOZ_HOME: `${T}/home`, CLOZ_ORCH_DIR: D, CLOZ_DIR: D,
		CLOZ_SCRIPTS: S, CLOZ_JEVOS_CMD: "/bin/true", CLOZ_SPAWN_CMD: `${T}/spawn`, GIT_AUTHOR_NAME: "t", GIT_AUTHOR_EMAIL: "t@t", GIT_COMMITTER_NAME: "t", GIT_COMMITTER_EMAIL: "t@t" };
	const issues = join(repo, ".scratch/g/issues"), log = join(T, "spawns");
	for (const d of [`${T}/bin`, `${T}/home`, issues, ...["inbox", "panes", "meta", "tickets", "done"].map((x) => join(D, x))]) mkdirSync(d, { recursive: true });
	writeFileSync(log, "");
	writeFileSync(`${T}/spawn`, `#!/bin/sh\necho "$3" >> ${log}; echo p > ${D}/panes/$3\n`); chmodSync(`${T}/spawn`, 0o755);
	writeFileSync(`${T}/bin/herdr`, "#!/bin/sh\nexit 1\n"); chmodSync(`${T}/bin/herdr`, 0o755);
	const git = (...a: string[]) => sh("git", a, repo, env);
	await git("init", "-q", "-b", "develop"); writeFileSync(`${repo}/a`, "a\n"); await git("add", "a"); await git("commit", "-qm", "init");
	writeFileSync(`${issues}/../spec.md`, ""); writeFileSync(`${issues}/../.approved`, "spec\ntickets\n");
	writeFileSync(`${issues}/01-w.md`, "# 01\n**Blocked by:** None\n- [ ] x\n");
	writeFileSync(`${D}/meta/01-w.json`, '{"profile":"implement","skill":"cloz-implement"}');

	const report = (id: string, st: string) => writeFileSync(`${D}/inbox/${id}.md`, `STATUS: ${st}\nCHECKS: ok\n`);
	const work = async (id: string) => {
		const p = (await sh(`${S}/wt.sh`, ["new", "g", id], repo, env)).out.trim().split("\n").at(-1)!;
		writeFileSync(`${p}/${id}.txt`, `${id}\n`); report(id, "DONE");
	};
	const coordinate = async (cmd: string, args: string[]) => {
		const call = calls.length, count = `${T}/count`;
		rmSync(count, { force: true });
		const r = await sh(cmd, args, repo, { ...env, NODE_OPTIONS: `--import=${here}/crash.mjs`, CRASH_COUNT: count, CRASH_AT: crash?.call === call ? String(crash.op) : "" });
		killed ||= r.code === "SIGKILL";
		calls.push(existsSync(count) ? Number(readFileSync(count, "utf8")) : 0);
		return r;
	};
	const unhandled = () => readdirSync(`${D}/inbox`).filter((f) => f.endsWith(".md")).map((f) => f.slice(0, -3)).filter((id) => !existsSync(`${D}/done/${id}`));
	const spawned = () => readFileSync(log, "utf8").split("\n").filter(Boolean);
	const decisions = () => { try { return readdirSync(`${T}/home/decisions`).filter((f) => f.endsWith(".md")).map((f) => f.slice(0, -3)); } catch { return []; } };

	await work("01-w");
	let questions: string[] = [], answered = false, last = "", killed = false;
	const worked = new Set<string>(), everAsked = new Set<string>();
	for (let round = 0; round < 14; round++) {
		const before = JSON.stringify([spawned(), unhandled(), questions, answered, calls.length && last]);
		if (kind === "cloz") {
			for (const id of unhandled()) if (!killed) last = (await coordinate(`${S}/finish.sh`, [id])).out;
			await sh(`${S}/finish.sh`, ["--orphans"], repo, env);
			questions = decisions();
		} else {
			const r = await coordinate("node", [`${here}/flow.mts`, "advance", "01-w", "g"]); last = r.out;
			try { const w = JSON.parse(r.out.trim().split("\n").at(-1)!).waiting; questions = w?.question ? [w.question] : []; } catch { /* killed */ }
		}
		if (killed) { killed = false; continue; } // restarted before anybody answers or works
		for (const q of questions) everAsked.add(q);
		for (const id of new Set(spawned())) { // the workers do their job
			if (worked.has(id)) continue;
			worked.add(id);
			if (!id.endsWith("-review")) await work(id);
			else report(id, id.startsWith("01-") || kase === "asks" ? "FAIL" : "DONE");
		}
		if (questions.length && !answered && kase === "asks" && spawned().some((s) => /fix.*-review$/.test(s))) {
			answered = true;
			last = (kind === "cloz" ? await sh(`${S}/decide.sh`, ["answer", questions.at(-1)!, "accept"], repo, env)
				: await sh("node", [`${here}/flow.mts`, "answer", "01-w", "accept"], repo, env)).out;
		}
		if (JSON.stringify([spawned(), unhandled(), questions, answered, calls.length && last]) === before) break;
	}
	const has = async (f: string) => (await git("cat-file", "-e", `feat/g:${f}`)).code === 0;
	const fix = spawned().find((s) => /-fix-w$/.test(s)) ?? "";
	const merged = await has("01-w.txt") && !!fix && await has(`${fix}.txt`);
	const merges = Number((await git("rev-list", "--count", "--merges", "feat/g")).out);
	const dup = spawned().filter((s, i, a) => a.indexOf(s) !== i);
	const left = readdirSync(`${D}/wt`).filter((f) => f.endsWith(".env"));
	const expected = kase === "asks" ? 1 : 0, asked = everAsked.size;
	const result = dup.length || merges > 1 || spawned().length > 3 ? "DUPLICATED" : merged && !left.length && asked === expected ? "ok"
		: merged ? "merged, untidy" : asked ? "asks human" : "STUCK";
	const detail = `spawned=${spawned()} merges=${merges} asked=${asked} left=${left}${result === "ok" ? "" : ` last=${last.trim().split("\n").at(-1)?.slice(0, 160)}`}`;
	rmSync(T, { recursive: true, force: true });
	return { result, calls, detail };
}

if (process.argv[2] === "base") { for (const k of ["cloz","graph"] as Kind[]) for (const c of ["fixed","asks"] as Case[]) { const t = Date.now(); console.log(k, c, await scenario(k, c), Date.now() - t); } process.exit(); }
const [only, jobs = "8"] = process.argv.slice(2);
for (const kind of (["cloz", "graph"] as Kind[]).filter((k) => !only || only === "all" || k === only)) for (const kase of ["fixed", "asks"] as Case[]) {
	const t = Date.now(), base = await scenario(kind, kase);
	console.log(`\n${kind}/${kase}: no crash -> ${base.result}; operations per call ${base.calls} (${Date.now() - t} ms)  ${base.detail}`);
	if (base.result !== "ok") continue;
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
	console.log(bad.sort().join("\n"));
}
