// cloz-decide (usage in ../decide.sh). Messages, scoring, events and worker liveness stay in the shell scripts.
import { execFileSync, spawnSync } from "node:child_process";
import { appendFileSync, existsSync, mkdirSync, readFileSync, realpathSync, statSync } from "node:fs";
import { homedir } from "node:os";
import { basename, dirname, join, resolve } from "node:path";
import { curProject, inScope, rankedRow } from "./decision-list.mts";
import { field, footer, fullField, header, headerValue, localeSort, lock, markdownFiles, move, read, reportStatus, unlock, update, write } from "./state.mts";

const lib = import.meta.dirname;
const scripts = dirname(lib);
const D = join(process.env.CLOZ_HOME || join(homedir(), ".local/state/cloz"), "decisions");
const DONE = join(D, "done");

class Exit extends Error {
	code: number;
	constructor(message: string, code = 1) { super(message); this.code = code; }
}
const need = (value: string | undefined, what: string): string => {
	if (!value) throw new Exit(`${what} required`);
	return value;
};

// Arguments are positional ($1, $2, ...), never pasted into the program text, so no value can run as a command.
function bash(program: string, args: string[], stdout: "pipe" | "inherit" = "pipe"): string {
	const r = spawnSync("bash", ["-c", program, "cloz-decide", ...args], { encoding: "utf8", stdio: ["ignore", stdout, "inherit"] });
	return r.stdout ?? "";
}

let clozDirMemo: string | undefined;
const clozDir = (): string => (clozDirMemo ??= process.env.CLOZ_DIR || bash('. "$1" >/dev/null 2>&1 && printf %s "$CLOZ_DIR"', [join(scripts, "lib.sh")]));

/** ISO 8601 with local offset, as `date -Is`. */
function isoNow(): string {
	const d = new Date();
	const off = -d.getTimezoneOffset();
	const p = (n: number) => String(Math.trunc(Math.abs(n))).padStart(2, "0");
	return `${d.getFullYear()}-${p(d.getMonth() + 1)}-${p(d.getDate())}T${p(d.getHours())}:${p(d.getMinutes())}:${p(d.getSeconds())}${off < 0 ? "-" : "+"}${p(off / 60)}:${p(off % 60)}`;
}
const nowSeconds = () => Math.floor(Date.now() / 1000);

const idOf = (f: string) => basename(f, ".md");
const openFile = (id: string) => join(D, `${id}.md`);
const has = (f: string, key: string) => field(read(f), key) !== "";
/** Change the status in the header only. */
const setStatus = (f: string, status: string) => update(f, (t) => {
	const lines = t.split("\n");
	for (let i = 0; i < lines.length && lines[i] !== "---"; i++) lines[i] = lines[i].replace(/^status: open/, () => `status: ${status}`);
	return lines.join("\n");
});
const addHeader = (f: string, added: string) => update(f, (t) => t.replace(/^---$/m, () => `${added}\n---`));
const append = (f: string, lines: string) => update(f, (t) => t + lines);

const MSG = '. "$1/msglog.sh"; CLOZ_DIR=$2; ';

/** Take the decisions lock; false when another process moved this decision away meanwhile. */
function claim(f: string): boolean {
	lock(join(D, ".lock"));
	return existsSync(f);
}
// Messages wait until the lock is released: sending to a worker can be slow.
const notices: (() => void)[] = [];
function release(): void {
	unlock();
	for (const notice of notices.splice(0)) notice();
}

function close(id: string, text: string, by: string): void {
	const f = openFile(id);
	setStatus(f, "answered");
	append(f, `answer: ${text}\nanswered_by: ${by}\nanswered: ${isoNow()}\n`);
	const done = join(DONE, `${id}.md`);
	move(f, done);
	const t = read(done);
	const from = field(t, "from");
	notices.push(() => {
	// Message log, then tell the asker its answer is ready (best effort; the answer file is the source of truth).
	bash(MSG + `. "$1/names.sh"
msglog human "\${3:-$4}" decision "$5" "$6"; msglog "$4" human decision "$7" "$6" read
[ -n "$3" ] && [ "$3" != none ] && herdr agent get "$(agent_name "$3")" >/dev/null 2>&1 \\
  && CLOZ_MSG_REF=$6 "$8/send.sh" "$3" "decision $6 answered; read $9 and continue" || true`,
		[lib, clozDir(), field(t, "worker"), from, text, id, field(t, "title"), scripts, done], "inherit");
	accept(t, text, by);
	});
}

/** The work a decision's "accept" is about, when the human answered that. */
export function accepted(t: string, answer: string, by: string): { dir: string; id: string; sha: string; version: string } | null {
	const report = /Review report: (.+)\/inbox\/([^/\n]+)-review\.md\./.exec(t);
	const work = / Work: ([0-9a-f]+) ([^ ;\n]+);/.exec(t);
	if (by !== "human" || !/^accept\b/i.test(answer) || !report || !work) return null;
	return { dir: report[1], id: report[2], sha: work[1], version: work[2] };
}

/** "accept" on a failed review merges that work (finish.sh --accept refuses anything newer). */
function accept(t: string, answer: string, by: string): void {
	const a = accepted(t, answer, by);
	if (!a) return;
	bash('cd "$(cat "$1/roots/$2" 2>/dev/null || pwd)" && CLOZ_ORCH_DIR=$1 "$3/finish.sh" --accept "$2" "$4" "$5"', [a.dir, a.id, scripts, a.sha, a.version], "inherit");
}

const markStale = (f: string, reason: string) => { if (!has(f, "stale") && claim(f) && !has(f, "stale")) addHeader(f, `stale: yes\nstale_reason: ${headerValue(reason)}`); };

/** A STALE decision created 3+ days ago leaves the list, unanswered (no message, no answer recorded). */
function archive(f: string): void {
	if (!has(f, "stale")) return;
	const created = field(read(f), "created");
	if (!/^\d{4}-\d\d-\d\dT/.test(created)) return;
	const at = Date.parse(created);
	if (Number.isNaN(at) || Date.now() - at < 3 * 86400_000 || !claim(f)) return;
	setStatus(f, "unanswered");
	move(f, join(DONE, basename(f)));
	process.stderr.write(`sweep: ${idOf(f)} archived unanswered\n`);
}

// Liveness is lib/agent-state.sh's worker_gone, asked once for all asking workers instead of once per decision.
let goneMemo: Set<string> | undefined;
function goneWorkers(files: string[]): Set<string> {
	if (goneMemo) return goneMemo;
	// panes/<w> only exists for spawned workers (finish.sh removes it)
	const spawned = [...new Set(files.map((f) => field(read(f), "worker")))].filter((w) => w && w !== "none" && existsSync(join(clozDir(), "panes", w)));
	const out = spawned.length === 0 ? "" : bash(`. "$1/agent-state.sh"; CLOZ_DIR=$2; shift 2
command -v herdr >/dev/null 2>&1 || exit 0
for w; do worker_gone "$w" && printf '%s\\n' "$w"; done; true`, [lib, clozDir(), ...spawned]);
	return (goneMemo = new Set(out.split("\n")));
}

/** Mark STALE when the asking worker reported DONE after asking, or is gone. */
function staleByWorker(f: string, files: string[]): void {
	const w = field(read(f), "worker");
	if (!clozDir() || !w || w === "none") return;
	const parsed = Date.parse(field(read(f), "created"));
	const created = Number.isNaN(parsed) ? nowSeconds() : Math.floor(parsed / 1000);
	const report = join(clozDir(), "inbox", `${w}.md`);
	const s = statSync(report, { throwIfNoEntry: false });
	if (s && s.size > 0 && Math.floor(s.mtimeMs / 1000) > created && reportStatus(read(report)) === "DONE") markStale(f, `worker ${w} reported DONE`);
	else if (goneWorkers(files).has(w)) markStale(f, `worker ${w} gone`);
}

function sweep(): void {
	const files = markdownFiles(D);
	const now = nowSeconds();
	for (const f of files) {
		const t = read(f);
		if (!t) continue;
		const def = footer(t, "default_if_ignored");
		const hasDefault = def !== "" && def !== "none";
		const exp = field(t, "expires_at");
		if (/^\d+$/.test(exp) && now >= Number(exp)) {
			if (field(t, "urgency") === "whenever" && hasDefault) {
				if (claim(f)) {
					close(idOf(f), `DEFAULT (expired, nobody answered): ${def}`, "default");
					process.stderr.write(`sweep: ${idOf(f)} answered with its default\n`);
				}
			} else {
				markStale(f, "expired");
				if (!hasDefault) archive(f);
			}
			continue;
		}
		staleByWorker(f, files);
		if (!hasDefault) archive(f);
	}
	release();
}

/** Shadow-score an open decision; mark or leave, never close. */
function score(id: string): void {
	const f = openFile(id);
	if (!existsSync(f)) throw new Exit(`no open decision ${id}`);
	const t = read(f);
	const lines = t.replace(/\n$/, "").split("\n");
	const start = lines.indexOf("---");
	const end = lines.lastIndexOf("options:");
	const context = start < 0 ? [] : lines.slice(start + 1, end < start ? -1 : end);
	const input = `${fullField(t, "title")} | ${context.map((l) => `${l} `).join("")}`;
	const sc = bash('. "$1/jevos-score.sh"; jevos_score "$2" "$3"', [lib, input, "Does this decision need a human to decide?"]);
	const n = sc ? Number(sc) : null;
	const outcome = n === null ? "skipped" : n >= 0.9 ? "act" : n <= 0.1 ? "ignore" : "human";
	if ((outcome === "act" || outcome === "ignore") && claim(f) && !has(f, "escalation")) addHeader(f, `escalation: ${outcome}`);
	release();
	appendFileSync(join(D, "log.jsonl"), `${JSON.stringify({ ts: isoNow(), id, input, score: n, outcome })}\n`);
}

const FLAGS = ["from", "title", "urgency", "project", "type", "worker", "ctx", "rec", "default", "expires", "supersedes", "preview", "why", "example"];

function create(argv: string[]): string {
	const a: Record<string, string> = {};
	let opts: string[] = [];
	for (let i = 0; i < argv.length; i += 2) {
		const name = argv[i].slice(2);
		if (!argv[i].startsWith("--") || (name !== "opt" && !FLAGS.includes(name))) throw new Exit(`unknown flag ${argv[i]}`, 2);
		const value = argv[i + 1];
		if (value === undefined) throw new Exit(`${argv[i]} needs a value`);
		if (name === "opt") opts.push(value); else a[name] = value;
	}
	const project = a.project || curProject();
	const { from, title } = a;
	if (!from || !title) throw new Exit("need --from and --title", 2);
	const urgency = a.urgency ?? "today";
	if (!["now", "today", "whenever"].includes(urgency)) throw new Exit("urgency must be now|today|whenever", 2);
	const type = a.type ?? "decision";
	if (type === "decision") { if (opts.length < 2) throw new Exit("decision needs >=2 --opt", 2); }
	else if (type === "approval") {
		if (!a.preview || !statSync(a.preview, { throwIfNoEntry: false })?.isFile()) throw new Exit("approval needs --preview FILE (the exact artifact to approve)", 2);
		if (opts.length < 2) opts = ["approve: go ahead as shown", "reject: do not"];
	} else if (type === "info") { if (opts.length < 1) opts = ["ack: seen"]; }
	else throw new Exit("type must be decision|approval|info", 2);
	const worker = a.worker || from;
	const opened = (id: string) => spawnSync(join(scripts, "emit.sh"), ["decision.opened", `id=${id}`, `worker=${worker}`, `title=${title}`, `urgency=${urgency}`, `kind=${type}`], { stdio: "inherit" });
	// CLOZ_ONCE (set by cloz-finish, names the state dir and report version; decisions/ is shared by every repo): a step run again after a kill finds its question, open or answered.
	const once = process.env.CLOZ_ONCE ? headerValue(`${process.env.CLOZ_ONCE} ${from} ${title}`) : "";
	const asked = once && [...markdownFiles(D), ...markdownFiles(DONE)].find((f) => header(read(f)).includes(`once: ${once}`));
	if (asked) { opened(idOf(asked)); return idOf(asked); }
	const hours = a.expires || { now: "none", today: "24", whenever: "72" }[urgency]!;
	if (hours !== "none" && !/^\d+$/.test(hours)) throw new Exit("--expires takes a number of hours");
	const expires = hours === "none" ? "none" : String(nowSeconds() + Number(hours) * 3600);
	const stamp = isoNow().slice(0, 19).replace(/[-:]/g, "").replace("T", "-");
	const id = `${stamp}-${from}-${Math.floor(Math.random() * 32768)}`;
	const old = a.supersedes ? openFile(a.supersedes) : "";
	if (old && claim(old)) { // newer decision replaces an older open one
		setStatus(old, "superseded");
		append(old, `superseded_by: ${id}\n`);
		move(old, join(DONE, basename(old)));
	}
	release();
	const preview = !a.preview ? "" : existsSync(a.preview) ? realpathSync(a.preview) : resolve(a.preview);
	write(openFile(id), [
		`id: ${id}`, `from: ${headerValue(from)}`, `worker: ${headerValue(worker)}`, `type: ${type}`, `project: ${headerValue(project)}`,
		`urgency: ${urgency}`, "status: open", `created: ${isoNow()}`, `expires_at: ${expires}`,
		`preview: ${headerValue(preview)}`, `why: ${headerValue(a.why ?? "")}`, `example: ${headerValue(a.example ?? "")}`, `title: ${headerValue(title)}`, ...(once ? [`once: ${once}`] : []), "---",
		a.ctx ?? "", "", "options:", ...opts.map((o) => `- ${o}`),
		`recommended: ${a.rec || "none"}`, `default_if_ignored: ${a.default || "none"}`, "",
	].join("\n"));
	bash(MSG + 'msglog "$3" human decision "$4" "$5"', [lib, clozDir(), from, title, id]);
	try { score(id); } catch { /* best effort */ }
	opened(id);
	return id;
}

/** `new`, for a TypeScript caller: throws when it could not be filed. */
export function file(argv: string[], stateDirOfCaller: string): string {
	clozDirMemo = stateDirOfCaller;
	mkdirSync(DONE, { recursive: true });
	try { return create(argv); } finally { release(); }
}

function projectArg(argv: string[], flags: string[]): { project: string; set: Set<string> } {
	let project: string | undefined;
	const set = new Set<string>();
	for (let i = 0; i < argv.length; i++) {
		if (argv[i] === "--project") project = need(argv[++i], "project");
		else if (flags.includes(argv[i])) set.add(argv[i]);
	}
	return { project: project ?? curProject(), set };
}

function list(argv: string[]): void {
	const { project, set } = projectArg(argv, ["--all", "--no-sweep"]);
	if (!set.has("--no-sweep")) sweep();
	const files = [...markdownFiles(D), ...(set.has("--all") ? markdownFiles(DONE) : [])].filter((f) => read(f) && inScope(project)(f));
	if (files.length === 0) return void console.log("none");
	const rows = files.map(rankedRow);
	process.stdout.write(localeSort(rows).map((r) => `${r.slice(2)}\n`).join(""));
}

/** The "- label: text" entries between the last "options:" line and the footer; an entry may span several lines. */
function options(text: string): string[] {
	const lines = text.split("\n");
	const entries: string[] = [];
	for (const l of lines.slice(lines.lastIndexOf("options:") + 1, lines.findLastIndex((l) => l.startsWith("recommended: ")))) {
		if (l.startsWith("- ")) entries.push(l.slice(2));
		else if (entries.length) entries[entries.length - 1] += `\n${l}`;
	}
	return entries;
}

function pending(argv: string[]): void { // open decisions as ready-to-use ask_user_question payloads (--json), else one line each
	const { project, set } = projectArg(argv, ["--json"]);
	sweep();
	const files = localeSort(markdownFiles(D)).filter((f) => read(f) && inScope(project)(f));
	if (files.length === 0) return;
	if (!set.has("--json")) return void process.stdout.write(files.map((f) => `${idOf(f)}: ${field(read(f), "title")}\n`).join(""));
	const stale = files.filter((f) => has(f, "stale"));
	const questions: object[] = files.filter((f) => !has(f, "stale")).map((f) => {
		const t = read(f);
		const why = fullField(t, "why"), example = fullField(t, "example"), rec = footer(t, "recommended");
		return {
			id: idOf(f),
			question: [field(t, "title"), ...(why ? [`Why: ${why}`] : []), ...(example ? [`Example: ${example}`] : [])].join("\n"),
			header: "Decision", multiSelect: false, preview: field(t, "preview"),
			options: options(t).map((o) => {
				const label = o.split(": ")[0];
				return { label: label === rec ? `${label} (Recommended)` : label, description: o };
			}),
		};
	});
	if (stale.length) { // all obsolete ones in ONE question
		const items = stale.map((f) => `${idOf(f)}: ${field(read(f), "title")} [${field(read(f), "stale_reason")}]`);
		questions.push({
			id: "stale", question: `Obsolete decisions, dismiss them?\n${items.join("\n")}`, header: "Stale", multiSelect: false, preview: "",
			options: [{ label: "dismiss (Recommended)", description: 'answer each "obsolete"' }, { label: "keep", description: "leave them open" }],
		});
	}
	let out = `NOTIFY HUMAN: ${files.length} pending worker decision(s) -- ask_user_question NOW (one call per line below), then cloz-decide answer <id> "<choice>"; for the STALE group answer each id "obsolete" if dismissed\n`;
	for (let i = 0; i < questions.length; i += 4) out += `${JSON.stringify({ questions: questions.slice(i, i + 4) })}\n`;
	process.stdout.write(out);
}

function usage(): void {
	const comments = readFileSync(join(scripts, "decide.sh"), "utf8").split("\n").slice(1);
	process.stdout.write(`${comments.slice(0, comments.findIndex((l) => !l.startsWith("#"))).join("\n")}\n`);
	process.exitCode = 2;
}

function command([cmd, ...argv]: string[]): void {
	mkdirSync(DONE, { recursive: true });
	switch (cmd) {
		case "new": return console.log(create(argv));
		case "list": return list(argv);
		case "pending": return pending(argv);
		case "show": {
			const id = need(argv[0], "id");
			const text = read(openFile(id)) || read(join(DONE, `${id}.md`)); // open first: a file only moves to done/
			if (!text) throw new Exit(`no decision ${id}`);
			return void process.stdout.write(text);
		}
		case "answer": {
			const id = need(argv[0], "id");
			const text = need(argv[1], "text");
			if (!claim(openFile(id))) throw new Exit(`no open decision ${id}`);
			close(id, text, "human");
			release();
			return console.log("ok");
		}
		case "score": score(need(argv[0], "id")); return console.log("ok");
		case "mark": {
			const id = need(argv[0], "id");
			if (!claim(openFile(id))) throw new Exit(`no open decision ${id}`);
			const mark = need(argv[1], "act|ignore");
			if (mark !== "act" && mark !== "ignore") throw new Exit("mark must be act|ignore", 2);
			if (!has(openFile(id), "escalation")) addHeader(openFile(id), `escalation: ${mark}`);
			return console.log("ok");
		}
		case "sweep": return sweep();
		default: return usage();
	}
}

export function main(argv: string[]): void {
	process.stdout.on("error", () => process.exit()); // a reader like `head -1` may close the pipe early
	try { command(argv); }
	catch (e) {
		process.stderr.write(`${(e as Error).message}\n`);
		process.exitCode = e instanceof Exit ? e.code : 1;
	} finally { release(); } // a sweep that failed halfway still sends what it closed
}
