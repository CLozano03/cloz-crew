// cloz-status (usage in ../status.sh). Feature lookup, ownership and worker liveness stay in the shell scripts (lib.sh, agent-state.sh).
import { spawnSync } from "node:child_process";
import { existsSync, readFileSync, readdirSync, realpathSync, statSync, writeFileSync } from "node:fs";
import { homedir } from "node:os";
import { basename, dirname, join, resolve } from "node:path";
import { featureCost, featureOfPath, projectOf } from "./cost.mts";
import { inScope, rankedRow } from "./decision-list.mts";
import { field, footer, localeSort, markdownFiles, read, reportStatus } from "./state.mts";

const lib = import.meta.dirname;
const home = process.env.CLOZ_HOME || join(homedir(), ".local/state/cloz");

class Exit extends Error {
	code: number;
	constructor(message: string, code = 2) { super(message); this.code = code; }
}

// Arguments are positional, never pasted into the program text, so no value can run as a command.
function bash(program: string, args: string[]): string[] {
	const r = spawnSync("bash", ["-c", program, "cloz-status", ...args], { encoding: "utf8", stdio: ["ignore", "pipe", "inherit"], maxBuffer: Infinity });
	if (r.status !== 0) throw new Exit("", r.status ?? 1); // bash already said why
	return r.stdout.split("\0");
}

const size = (path: string) => statSync(path, { throwIfNoEntry: false })?.size ?? 0;
const isFile = (path: string) => statSync(path, { throwIfNoEntry: false })?.isFile() ?? false;

interface Ticket { name: string; nn: string; file: string; blockers: string[]; state: string; worker: string; held?: string }

function tickets(dir: string): Ticket[] {
	let names: string[] = [];
	try { names = readdirSync(dir).filter((n) => /^[0-9].*\.md$/s.test(n) && isFile(join(dir, n))); } catch { /* unreadable: no tickets */ }
	return localeSort(names).map((n) => {
		const name = basename(n, ".md"), file = `${dir}/${name}.md`;
		const line = read(file).split("\n").find((l) => /blocked by/i.test(l)) ?? "";
		const found = /none/i.test(line) ? [] : line.slice(line.indexOf(":") + 1).match(/(?<![\p{L}\p{N}_])[0-9]{2}(?![\p{L}\p{N}_])/gu) ?? [];
		return { name, nn: /^[0-9]*/.exec(name)![0], file, blockers: [...new Set(found)].sort(), state: "NONE", worker: "-" };
	});
}

const candidates = (t: Ticket) => [t.name, t.nn, `t${t.nn}`];

/** One bash process for every question only the shell scripts can answer. A query is [kind, a, b, c]. */
function ask(queries: string[][], clozDir: string, root: string, dec: string): (query: string[]) => string {
	const answers = queries.length === 0 ? [] : bash(`set -uo pipefail; . "$1/agent-state.sh"; CLOZ_DIR=$2 root=$3 dec=$4; shift 4
while [ $# -gt 0 ]; do
  case $1 in
    owns) owns "$2" "$3" \${4:+"$4"} && printf 1 ;;
    gone) command -v herdr >/dev/null 2>&1 && worker_gone "$2" && printf 1 ;;
    agent) printf %s "$(agent_state "$2" "$3" "$4")" ;;
  esac
  printf '\\0'; shift 4
done`, [lib, clozDir, root, dec, ...queries.flat()]);
	const byQuery = new Map(queries.map((q, i) => [q.join("\0"), answers[i]]));
	return (q) => byQuery.get(q.join("\0")) ?? "";
}

const ownsQuery = (id: string, file: string, report = "") => ["owns", id, file, report];
const goneQuery = (id: string) => ["gone", id, "", ""];
const agentQuery = (t: Ticket) => ["agent", t.name, t.nn, t.file];

interface Queued { id: string; root: string; ticket: string }

function queue(): Queued[] {
	const dir = join(home, "queue");
	let names: string[] = [];
	try { names = readdirSync(dir).filter((n) => n.endsWith(".json") && !n.startsWith(".")); } catch { /* no queue */ }
	return names.flatMap((n) => {
		try { return [JSON.parse(read(join(dir, n))) as Queued].filter(Boolean); } catch { return []; } // half-written or malformed
	});
}

function openDecisions(root: string): string[] {
	try {
		return markdownFiles(join(home, "decisions")).filter((f) => read(f) && inScope(basename(root))(f)).map((f) => rankedRow(f).slice(2));
	} catch { return []; }
}

/** Did the human accept this failed review? The decision finish.sh filed is found by the report path in its context; only an "accept" answer releases. */
function answered(report: string): boolean {
	const written = Math.floor((statSync(report, { throwIfNoEntry: false })?.mtimeMs ?? Infinity) / 1000);
	return markdownFiles(join(home, "decisions", "done")).some((f) => {
		const t = read(f);
		// created >= written: an answer about an earlier report at the same path does not count
		return field(t, "status") === "answered" && /^accept\b/i.test(footer(t, "answer")) && t.includes(`Review report: ${report}`) && Date.parse(field(t, "created")) / 1000 >= written;
	});
}

/** The ticket file a fix ticket names in `Fix-of:`, resolved; "" when it is not one. */
function fixOf(t: Ticket): string {
	const path = /^Fix-of: *(.+)$/m.exec(read(t.file))?.[1];
	try { return path ? realpathSync(path.trim()) : ""; } catch { return ""; }
}

/** The worker's latest progress line (cloz-progress). */
const lastLine = (clozDir: string, id: string) => read(join(clozDir, "log", `${id}.log`)).replace(/\n$/, "").split("\n").at(-1)!;

function main(argv: string[]): void {
	let mode = "summary", arg = "";
	for (const a of argv) {
		if (a === "--detail" || a === "--json" || a === "--changed") mode = a.slice(2);
		else if (a === "-h" || a === "--help") return void process.stdout.write(`${readFileSync(join(dirname(lib), "status.sh"), "utf8").split("\n").slice(1, 19).join("\n")}\n`);
		else if (a.startsWith("-")) throw new Exit(`unknown flag ${a}`);
		else arg = a;
	}
	const [root, clozDir, dir] = bash('set -euo pipefail; . "$1/../lib.sh"; dir=$(current_issues_dir "$2") || exit 2; printf \'%s\\0%s\\0%s\' "$root" "$CLOZ_DIR" "$dir"', [lib, arg]);
	if (!statSync(dir, { throwIfNoEntry: false })?.isDirectory()) throw new Exit(`not a directory: ${dir}`);
	const all = tickets(dir);
	if (all.length === 0) throw new Exit(`no tickets (NN-*.md) in ${dir}`);

	const report = (id: string) => join(clozDir, "inbox", `${id}.md`);
	const pane = (id: string) => isFile(join(clozDir, "panes", id));
	const herdr = process.env.HERDR_ENV === "1";
	const rows = openDecisions(root);
	const queries: string[][] = [];
	for (const t of all) {
		for (const id of candidates(t)) {
			if (id !== t.name && size(report(id)) > 0) queries.push(ownsQuery(id, t.file, report(id)));
			if (id !== t.name && pane(id)) queries.push(ownsQuery(id, t.file));
			if (herdr && pane(id)) queries.push(goneQuery(id));
			if (id !== t.name && size(report(`${id}-review`)) > 0) queries.push(ownsQuery(id, t.file, report(`${id}-review`)));
		}
		if (mode === "json") queries.push(agentQuery(t));
	}
	const answer = ask(queries, clozDir, root, rows.join("\n") || "none");

	const queued = queue();
	const workerState = (t: Ticket): [string, string] => {
		for (const id of candidates(t)) {
			const short = id !== t.name;
			if (size(report(id)) > 0 && (!short || answer(ownsQuery(id, t.file, report(id))))) {
				const st = reportStatus(read(report(id)));
				return [["DONE", "FAIL", "BLOCKED"].includes(st) ? st : "RUNNING", id];
			}
			if (queued.some((q) => q.id === id && q.root === root && (!short || (existsSync(t.file) && q.ticket === realpathSync(t.file))))) return ["QUEUED", id];
			// a short id without a pane has nothing left to show, owned or not
			if (pane(id) && (!short || answer(ownsQuery(id, t.file)))) return [herdr && answer(goneQuery(id)) ? "DEAD" : "RUNNING", id];
		}
		return ["NONE", "-"];
	};
	const byNumber = new Map<string, Ticket>();
	for (const t of all) { [t.state, t.worker] = workerState(t); byNumber.set(t.nn, t); }
	// A DONE ticket whose review failed is HELD until its fix passes review or the human answers the failed review.
	const review = (t: Ticket) => {
		const path = report(`${t.worker}-review`);
		const mine = t.worker !== "-" && size(path) > 0 && (t.worker === t.name || answer(ownsQuery(t.worker, t.file, path)));
		return { path, status: mine ? reportStatus(read(path)) : "" };
	};
	const failed = (t: Ticket) => ["FAIL", "BLOCKED"].includes(review(t).status);
	// DONE but not merged (finish.sh keeps review/<worker> until its review approves): never counts as done.
	for (const t of all) {
		const mark = t.state === "DONE" ? read(join(clozDir, "review", t.worker)) : "";
		if (!mark) continue;
		const outcome = mark.split("\n")[1];
		if (outcome === "conflict") t.state = "BLOCKED";
		else if (outcome === "held") { t.state = "BLOCKED"; t.held = "worker report BLOCKED"; } // the worker's report, not a review
		else if (pane(`${t.worker}-review`) || (!outcome && !failed(t))) t.state = "REVIEW";
		else { t.state = "HELD"; t.held = outcome ? `review ${outcome}` : `review ${review(t).status}`; }
	}
	// Every fix down the chain: a fix of a fix settles the first ticket too.
	const fixes = (t: Ticket): Ticket[] => {
		const chain = [t];
		for (const c of chain) chain.push(...all.filter((f) => !chain.includes(f) && fixOf(f) === realpathSync(c.file)));
		return chain.slice(1);
	};
	const cleared = (t: Ticket) => answered(review(t).path) || fixes(t).some((f) =>
		(f.state === "DONE" && review(f).status === "DONE") || (failed(f) && answered(review(f).path)));
	const held = all.filter((t) => t.state === "DONE" && failed(t) && !cleared(t));
	for (const t of held) { t.state = "HELD"; t.held = `review ${review(t).status}`; }
	held.push(...all.filter((t) => t.state === "HELD" && !held.includes(t)));
	// A fix that reported DONE is still in progress while its report is being handled or its review runs.
	const reviewing = all.filter((f) => {
		const id = `${f.worker}-review`;
		return (f.state === "DONE" && !review(f).status && (pane(f.worker) || pane(id) || queued.some((q) => q.id === id && q.root === root)))
			&& held.some((t) => fixes(t).includes(f));
	});
	reviewing.push(...all.filter((t) => t.state === "REVIEW"));
	// No worker yet: READY when every blocker is DONE (blockers that match no ticket are ignored), else WAITING.
	// One pass is enough: READY/WAITING are never DONE, so one ticket's outcome cannot flip another's.
	for (const t of all) {
		if (t.state === "NONE") t.state = t.blockers.some((n) => (byNumber.get(n)?.state ?? "DONE") !== "DONE") ? "WAITING" : "READY";
	}

	const stuck = held.filter((t) => !fixes(t).some((f) => reviewing.includes(f) || ["READY", "RUNNING", "QUEUED"].includes(f.state)));

	const ids = (state: string) => all.filter((t) => t.state === state).map((t) => t.nn);
	const ndec = rows.length, nurg = rows.filter((r) => r.includes("[now/")).length;
	const total = all.length, done = ids("DONE").length;
	const cost = featureCost(projectOf(dir), featureOfPath(resolve(dir)));
	if (mode === "json") {
		return void console.log(JSON.stringify({
			done, total, open_decisions: ndec, urgent_decisions: nurg, cost_usd: cost.usd,
			tickets: all.map((t) => ({
				ticket: t.name, state: t.state, agent_state: answer(agentQuery(t)) || null, worker: t.worker === "-" ? null : t.worker,
				last: lastLine(clozDir, t.worker) || null, blocked_by: t.blockers, held: t.held ?? null,
			})),
		}));
	}
	if (mode === "detail") {
		const table = all.map((t) => `${t.name}\t${t.state}\t${t.worker}\t${t.held ? `${t.held} ` : ""}${t.blockers.length ? `blocked-by: ${t.blockers.join(" ")} ` : ""}${lastLine(clozDir, t.worker)}\n`).join("");
		process.stdout.write(spawnSync("column", ["-t", "-s", "\t"], { input: table, encoding: "utf8", maxBuffer: Infinity }).stdout);
		return void console.log(`open decisions: ${ndec} (${nurg} urgent)`);
	}
	const parts = [`${done}/${total} listos`];
	for (const [state, label] of [["RUNNING", "en curso"], ["FAIL", "fallidos"], ["BLOCKED", "bloqueados (worker)"], ["HELD", "con review fallida"], ["REVIEW", "en revisión"], ["DEAD", "muertos sin reporte"], ["QUEUED", "en cola"], ["WAITING", "esperando"]]) {
		const n = ids(state);
		if (n.length) parts.push(`${n.length} ${label} (${n.join(", ")})`);
	}
	if (cost.usd !== null) parts.push(`${cost.partial ? "≥" : ""}${cost.usd.toFixed(2)} $`);
	const needs = ndec ? [`${ndec} decisión(es) abierta(s)${nurg ? ` (${nurg} urgente)` : ""}`] : [];
	for (const [state, label] of [["FAIL", "fallidos"], ["BLOCKED", "bloqueados"], ["DEAD", "muertos"], ["QUEUED", "en cola (presupuesto/cuota)"]]) {
		if (ids(state).length) needs.push(`${label} ${ids(state).join(", ")}`);
	}
	if (stuck.length) needs.push(`review fallida ${stuck.map((t) => t.nn).join(", ")}`);
	const next = done === total ? "todo listo: /code-review, docs (cloz-update-docs) y reporte final"
		: ids("READY").length ? `lanzar ${ids("READY").join(", ")} (cloz-spawn)`
		: ids("RUNNING").length ? `esperar ${ids("RUNNING").join(", ")}`
		: reviewing.length ? `esperar review de ${reviewing.map((t) => t.nn).join(", ")}`
		: "nada que lanzar: se necesita tu respuesta arriba";
	const out = [`Estado: ${parts.join(" · ")}`, ...(needs.length ? [`Necesito de ti: ${needs.join("; ")}`] : []), `Siguiente: ${next}`].join("\n");
	if (mode === "changed") {
		const sum = spawnSync("cksum", { input: out, encoding: "utf8" }).stdout.trimEnd();
		const last = join(clozDir, "status.last");
		if (read(last).replace(/\n+$/, "") === sum) return;
		writeFileSync(last, `${sum}\n`);
	}
	console.log(out);
}

process.stdout.on("error", () => process.exit()); // a reader like `head -8` may close the pipe early
try { main(process.argv.slice(2)); }
catch (e) {
	const { message } = e as Error;
	if (message) process.stderr.write(`${message}\n`);
	process.exitCode = e instanceof Exit ? e.code : 1;
}
