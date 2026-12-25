// cloz-finish (usage in ../finish.sh): everything after a worker reports. Git work (wt.sh), gates and launches stay in their
// own commands. Rule for errors: whatever cannot be read or run is never taken as approved; it throws or says "not merged".
import { spawn, spawnSync } from "node:child_process";
import { appendFileSync, closeSync, existsSync, mkdirSync, readFileSync, readdirSync, realpathSync, renameSync, rmSync, statSync, writeFileSync } from "node:fs";
import { constants, homedir } from "node:os";
import { basename, dirname, join } from "node:path";
import { file as fileDecision } from "./decide.mts";
import { agentName, cat, checksum, isFile, reviewed, stateDir, workerGone } from "./shared.mts";
import { flock, localeSort, reportStatus } from "./state.mts";
import { record as recordUsage } from "./usage.mts";

const scripts = dirname(import.meta.dirname);
const script = (name: string) => join(scripts, name);
const spawner = () => process.env.CLOZ_SPAWN_CMD || script("spawn.sh");
const home = process.env.HOME ?? homedir();
const clozHome = () => process.env.CLOZ_HOME || `${home}/.local/state/cloz`;

class Exit extends Error {
	code: number;
	constructor(message: string, code = 1) { super(message); this.code = code; }
}

let root = "", D = "";
const at = (...parts: string[]) => join(D, ...parts);

// A reader that stopped early (grep -q) must not abort the bookkeeping: its error is dropped.
const say = (text: string) => { process.stdout.write(`${text}\n`); };

const lastLine = (text: string) => text.split("\n").at(-1)!;
/** As `cat file 2>/dev/null || echo other`. */
const catOr = (path: string, other: string) => (existsSync(path) ? cat(path) : other);
const rootOf = (id: string) => catOr(at("roots", id), root);
const remove = (...paths: string[]) => { for (const p of paths) rmSync(p, { force: true }); };
/** Through a rename, so a kill never leaves half a record. */
function put(path: string, text: string): void {
	mkdirSync(dirname(path), { recursive: true });
	const tmp = at(`.${basename(path)}.${process.pid}.tmp`);
	writeFileSync(tmp, text);
	renameSync(tmp, path);
}

/** Exit status as the shell sees it. */
const statusOf = (r: { status: number | null; signal: NodeJS.Signals | null; error?: Error }) =>
	r.status ?? (r.signal ? 128 + constants.signals[r.signal] : 127);

/** Run with both outputs interleaved, as `out=$(cd cwd && cmd 2>&1)`. */
function run(command: string, args: string[], { cwd = "", env = {} }: { cwd?: string; env?: Record<string, string> } = {}): { out: string; status: number } {
	const r = spawnSync("bash", ["-c", 'exec 2>&1; [ -z "$1" ] || cd -- "$1" || exit 1; shift; exec "$@"', "cloz-finish", cwd, command, ...args],
		{ encoding: "utf8", stdio: ["ignore", "pipe", "inherit"], env: { ...process.env, ...env }, maxBuffer: Infinity });
	if (r.error) throw r.error;
	return { out: r.stdout.replace(/\n+$/, ""), status: statusOf(r) };
}
/** A command whose output nobody reads. */
const quiet = (command: string, args: string[], env: Record<string, string> = {}, cwd = "") =>
	statusOf(spawnSync(command, args, { stdio: "ignore", env: { ...process.env, ...env }, cwd: cwd || undefined }));

const emit = (...args: string[]) => { spawnSync(script("emit.sh"), args, { stdio: ["ignore", "ignore", "inherit"] }); };
function jira(...args: string[]): void { // jira.sh is a no-op unless configured: do not start it just to learn that
	if (process.env.CLOZ_JIRA_PROJECT || existsSync(`${home}/.config/cloz/jira.conf`)) quiet(script("jira.sh"), args);
}

/** git work happens in the worker's repo. */
const wt = (oroot: string, ...args: string[]) => run(script("wt.sh"), args, { cwd: oroot, env: { CLOZ_ORCH_DIR: D } });
const isCommit = (s: string) => /^[0-9a-f]{40,}$/.test(s);
/** `wt commit`: the commit holding the work, or why there is none. */
function commit(oroot: string, id: string): { sha: string; why: string } {
	const r = wt(oroot, "commit", id), line = lastLine(r.out);
	return r.status === 0 && isCommit(line) ? { sha: line, why: "" } : { sha: "", why: line || `wt commit ${id} failed (exit ${r.status})` };
}
const ancestor = (oroot: string, a: string, b: string) => quiet("git", ["-C", oroot || ".", "merge-base", "--is-ancestor", a, b]) === 0;

/** A value as `printf %q` wrote it. */
function unquote(v: string): string {
	if (v === "''") return "";
	const ansi = /^\$'(.*)'$/s.exec(v);
	if (!ansi) return v.replace(/\\(.)/g, "$1");
	const named: Record<string, string> = { n: "\n", t: "\t", r: "\r", E: "\x1b", a: "\x07", b: "\b", f: "\f", v: "\v" };
	const bytes = ansi[1].replace(/\\([0-7]{1,3}|.)|([^\\]+)/g, (_, esc: string, plain: string) =>
		plain !== undefined ? Buffer.from(plain).toString("latin1") : /^[0-7]/.test(esc) ? String.fromCharCode(parseInt(esc, 8)) : named[esc] ?? esc);
	return Buffer.from(bytes, "latin1").toString();
}
function worktree(id: string): { feature: string; branch: string; path: string; base: string } {
	const env = Object.fromEntries(readFileSync(at("wt", `${id}.env`), "utf8").split("\n").filter(Boolean)
		.map((l) => [l.slice(0, l.indexOf("=")), unquote(l.slice(l.indexOf("=") + 1))]));
	for (const k of ["feature", "branch", "path", "base"]) if (!env[k]) throw new Exit(`${at("wt", `${id}.env`)}: no ${k}=`);
	return env as ReturnType<typeof worktree>;
}

/** .scratch/<feature>/issues/<id>.md of a repo, first in the user's locale order. */
function ticketFiles(repo: string, id: string): string[] {
	let features: string[];
	try { features = readdirSync(`${repo}/.scratch`); } catch { return []; }
	return localeSort(features.filter((f) => !f.startsWith(".")).map((f) => `${repo}/.scratch/${f}/issues/${id}.md`).filter((p) => existsSync(p)));
}

// Review before merge: review/<id> = a DONE not merged yet. Line 1 = the reviewed commit, line 2 (only when the review cannot
// approve it) = dead|nolaunch|rejected|conflict|held. held = the worker's last report was not a passing DONE: no older review
// merges, commits or re-reviews the work; only a new passing DONE (or the human) lifts it. wt.sh merge removes it; cloz-status reads it.
const reviewFile = (id: string) => at("review", id);
const inReview = (id: string) => isFile(reviewFile(id));
const record = (id: string) => (inReview(id) ? readFileSync(reviewFile(id), "utf8").split("\n") : []);
const headOf = (id: string) => record(id)[0] ?? "";
const held = (id: string) => record(id)[1] === "held";
const mark = (id: string, outcome: string) => {
	if (!held(id)) put(reviewFile(id), `${readFileSync(reviewFile(id), "utf8").split("\n")[0]}\n${outcome}\n`);
};
const pane = (id: string) => isFile(at("panes", id));
/** fix-id -> the unmerged ticket whose branch it started from. */
const fixed = (id: string): string | null => (existsSync(at("fixof", id)) ? cat(at("fixof", id)) : null);
/** The commit the review of <id> was briefed with. */
const reviewing = (id: string) =>
	cat(at("briefs", `${id}-review.md`)).split("\n").findLast((l) => l.startsWith("Commit: "))?.slice("Commit: ".length) ?? "";

/** Which report of the worker: its mtime, as `stat -c %y` without spaces (decisions filed earlier carry it). */
function version(id: string): string {
	const s = statSync(at("inbox", `${id}.md`), { bigint: true, throwIfNoEntry: false });
	if (!s) return "0";
	const d = new Date(Number(s.mtimeNs / 1_000_000n));
	const p = (n: number, w = 2) => String(Math.trunc(Math.abs(n))).padStart(w, "0");
	const off = -d.getTimezoneOffset();
	return `${d.getFullYear()}-${p(d.getMonth() + 1)}-${p(d.getDate())}${p(d.getHours())}:${p(d.getMinutes())}:${p(d.getSeconds())}.` +
		`${String(s.mtimeNs % 1_000_000_000n).padStart(9, "0")}${off < 0 ? "-" : "+"}${p(off / 60)}${p(off % 60)}`;
}
const mtime = (path: string) => String(Math.floor(statSync(path).mtimeMs / 1000));

const unmerged = "Not merged (answering accept merges it)";

/** False, and says why, when it could not be filed. */
function decision(reviewId: string, title: string, context: string): boolean {
	try {
		const o = reviewId.replace(/-review$/, "");
		const work = inReview(o) ? ` Work: ${headOf(o)} ${version(o)};` : ""; // what "accept" merges
		fileDecision(["--from", reviewId, "--title", title, "--ctx", context + work, "--opt", "fix: respawn a worker on the findings",
			"--opt", "accept: ship as is", "--opt", "drop: abandon the ticket", "--rec", "fix"], D);
		return true;
	} catch (e) {
		say(`ERROR: the decision "${title}" could not be filed: ${lastLine((e as Error).message)}`);
		return false;
	}
}

/** No review will run, so a human decides. why: a spawn exit code, or text. */
function nolaunch(id: string, why: string): boolean {
	let m = "";
	if (inReview(id)) { mark(id, "nolaunch"); m = `${unmerged}. `; }
	return decision(`${id}-review`, `Review of ${id} could not be launched`,
		`Review report: ${at("inbox", `${id}-review.md`)}. ${m}${/^\d/.test(why) ? `cloz-spawn exit ${why}` : why}`);
}

/** One ready-to-use ask_user_question payload; the orchestrator must put it in a form in the same turn. */
const BLOCKED = ["retry: respawn with the fix", "direct: do it directly", "drop: abandon"];
function notifyHuman(title: string, context: string, options = BLOCKED): void {
	say(`NOTIFY HUMAN: ${title} -- ask_user_question NOW (not prose, no sleep loop)`);
	say(JSON.stringify({ questions: [{ question: `${title} — ${context}`, header: "Blocked", multiSelect: false,
		options: options.map((o) => ({ label: o.split(": ")[0], description: o })) }] }).replaceAll("\x7f", "\\u007f"));
}

// Detached: the human may be reading this pane. Close only after it has been unfocused CLOZ_FOCUS_GRACE s in a row; a gone pane ends the loop.
const CLOSE = `g=$2; n=0
while [ "$n" -lt "$g" ]; do
  o=$(herdr pane get "$1" 2>/dev/null) || exit 0
  case $o in *'"focused":true'*) n=0 ;; *) n=$((n+1)) ;; esac
  sleep 1
done
herdr pane close "$1" >/dev/null 2>&1`;
function closePane(id: string): void {
	const got = spawnSync("herdr", ["agent", "get", agentName(id, D)], { encoding: "utf8", stdio: ["ignore", "pipe", "ignore"] });
	const p = /"pane_id":"([^"]*)"/.exec(got.stdout ?? "")?.[1] || cat(at("panes", id));
	if (p) spawn("bash", ["-c", CLOSE, "cloz-close", p, process.env.CLOZ_FOCUS_GRACE || "10"], { detached: true, stdio: "ignore" }).unref();
	remove(at("panes", id), at("agents", id));
}

/** Queued launches of the review of <id> for this brief. */
function queued(id: string): string[] {
	const q = `${clozHome()}/queue`;
	let brief = at("briefs", `${id}-review.md`);
	try { brief = realpathSync(brief); } catch { /* not written yet */ }
	let names: string[];
	try { names = readdirSync(q); } catch { return []; }
	return names.filter((n) => !n.startsWith(".") && n.endsWith(`-${id}-review.json`)).map((n) => `${q}/${n}`).filter((f) => {
		try { return JSON.parse(readFileSync(f, "utf8")).ticket === brief; } catch { return false; }
	});
}

/** The worker's own warnings about its work ("RISK: none" is not one). */
const risks = (report: string) => report.split("\n").filter((l) => /^RISK:\s*(?!none\W*$)\S/i.test(l));

/** One review worker per report version of a DONE that passed both gates (or per new commit of work in review). */
function launchReview(id: string, oroot: string, notes?: string): void {
	// One review at a time: its brief records what it reviews, so it is not rewritten under it. Its verdict starts the next one.
	if (inReview(id) && pane(`${id}-review`)) return say(`NOT MERGED: a review of ${id} is still running; the new commit gets its own review after it.`);
	const rep = at("inbox", `${id}.md`), brief = at("briefs", `${id}-review.md`);
	notes ??= spawnSync(script("policy-check.sh"), [id], { encoding: "utf8", stdio: ["ignore", "pipe", "ignore"], maxBuffer: Infinity }).stdout ?? "";
	const lines = [
		`Review the work of task ${id}. Do not fix anything; report findings.`,
		`Ticket (spec is its sibling spec.md): ${ticketFiles(oroot, id)[0] ?? `not found for ${id}; ask via the report`}`,
		`Worker report: ${rep}`,
		...cat(rep).split("\n").filter((l) => /^(COMMIT|EVIDENCE):/.test(l)).slice(0, 3),
		...risks(cat(rep)).map((l) => `The worker warns, check it first: ${l}`),
		...notes.split("\n").filter((l) => l.startsWith("note: ")), // changed files outside Scope
	];
	if (inReview(id)) {
		const w = worktree(id), head = headOf(id), o = fixed(id);
		let base = w.base;
		lines.push(`Branch: ${w.branch}`, `Worktree: ${w.path}`, `Commit: ${head}`);
		if (o !== null && isFile(at("wt", `${o}.env`))) {
			base = worktree(o).base;
			lines.push(`It fixes ${o}, not merged yet: approving merges both, so review the whole diff.`);
		}
		lines.push(`Review that exact commit (git -C ${w.path} diff ${base} ${head}) against the ticket. STATUS: DONE if OK, FAIL with findings otherwise.`);
	} else lines.push("Review the commit/diff named above against the ticket. STATUS: DONE if OK, FAIL with findings otherwise.");
	put(brief, lines.map((l) => `${l}\n`).join(""));
	// Unmerged work: an earlier review's report must not speak for this commit (a queued launch would leave it in place).
	const old = at("inbox", `${id}-review.md`);
	if (inReview(id) && existsSync(old)) {
		mkdirSync(at("archive"), { recursive: true });
		renameSync(old, at("archive", `${id}-review.${BigInt(Date.now()) * 1_000_000n + process.hrtime.bigint() % 1_000_000n}.md`));
		remove(at("done", `${id}-review`));
	}
	// The brief lives outside the repo so it cannot be a .scratch ticket: documented escape CLOZ_ANY_TICKET=1 (ticket-check.sh), this call only.
	const rc = quiet(spawner(), ["review", "code-review", `${id}-review`, brief], { CLOZ_ANY_TICKET: "1" });
	if (rc === 0) remove(...queued(id)); // launched now: a queued copy would run it twice
	if (rc !== 0 && rc !== 4 && inReview(id)) // 4 = queued: it just waits
		say(`NOT MERGED: the review of ${id} could not be launched${nolaunch(id, String(rc)) ? "; decision filed (cloz-decide list)." : "."}`);
}

// A fix's branch starts at the ticket's: with the ticket's review record gone and that start not in the feature branch, the
// ticket's work was discarded (wt.sh drop), and merging the fix would bring it back.
function discarded(id: string, oroot: string): boolean {
	const o = fixed(id);
	if (o === null || inReview(o) || !isFile(at("wt", `${id}.env`))) return false;
	const w = worktree(id);
	return !ancestor(oroot, w.base, `feat/${w.feature}`);
}
/** A fix is outdated when the ticket it fixes holds work (or a FAIL) that the approved commit does not carry. */
function outdated(id: string, sha: string, oroot: string): boolean {
	if (discarded(id, oroot)) return true;
	const o = fixed(id);
	if (o === null || !inReview(o)) return false;
	if (held(o)) return true;
	const tip = commit(oroot, o).sha;
	return !(tip && ancestor(oroot, tip, sha));
}

/** Merge approved work. Merging a fix merges the ticket it fixes, so both worktrees are dropped. Returns id when a commit landed meanwhile. */
function mergeReviewed(id: string, sha: string, oroot: string): string {
	if (!isCommit(sha)) throw new Exit(`no reviewed commit for ${id}`); // wt.sh would merge the branch instead
	let o = fixed(id);
	if (o !== null && !inReview(o)) o = null;
	const merge = wt(oroot, "merge", id, sha);
	if (merge.status !== 0) {
		mark(id, "conflict");
		if (o !== null) mark(o, "conflict");
		const why = lastLine(merge.out);
		say(`STATUS: BLOCKED (policy: ${why})`);
		notifyHuman(`Worker ${id} approved but not merged`, why);
		jira("comment", id, `cloz: worker BLOCKED (policy: ${why})`);
		return "";
	}
	say(`MERGED: ${id} (review DONE).`);
	let again = "";
	if (wt(oroot, "drop", id).status !== 0) {
		const tip = commit(oroot, id).sha || sha;
		if (tip !== sha) { // landed during the merge
			put(reviewFile(id), `${tip}\n`);
			again = id;
			say(`NOT MERGED: ${tip} landed on ${id} during the merge; reviewing it.`);
		}
	}
	if (o === null) return again;
	const tip = commit(oroot, o).sha;
	remove(reviewFile(o));
	if (tip && wt(oroot, "drop", o).status === 0) say(`MERGED: ${o} (with its fix ${id}).`);
	else {
		put(reviewFile(o), `${tip || "-"}\nheld\n`);
		say(`NOT MERGED: newer commits on ${o} stay on its branch.`);
	}
	return again;
}

/** --accept: the human accepted a failed review. Merges exactly the work that decision was about, never newer work. */
function accept(id: string, sha: string, reportVersion: string): void {
	if (!inReview(id) || !isFile(at("wt", `${id}.env`))) return; // already merged or dropped
	const oroot = rootOf(id);
	const tip = commit(oroot, id), head = headOf(id);
	const free = () => !pane(id) && !held(id) && head === sha;
	let review = "";
	if (free() && tip.sha === sha && version(id) === reportVersion && !outdated(id, sha, oroot)) review = mergeReviewed(id, sha, oroot);
	else {
		if (tip.why) say(`NOT MERGED: cannot read the work of ${id}: ${tip.why}`);
		else say(`NOT MERGED: ${id} has newer work than the report you answered about (by hand: cloz-wt merge ${id}).`);
		if (free() && tip.sha && tip.sha !== sha) { put(reviewFile(id), `${tip.sha}\n`); review = id; }
	}
	if (review) launchReview(review, oroot);
}

/** --orphan: in review, but no reviewer runs, none is queued and nobody was asked (killed before the launch, or the worker died
 * after its review ended): launch the review again (a failed launch files the decision). */
function orphan(id: string): void {
	if (!inReview(id) || !isFile(at("wt", `${id}.env`)) || record(id)[1]) return;
	if (pane(id) || pane(`${id}-review`) || queued(id).length) return;
	for (const i of [id, `${id}-review`]) { // a report not handled yet: its own finish comes
		const report = at("inbox", `${i}.md`);
		if (isFile(report) && cat(at("done", i)) !== mtime(report)) return;
	}
	// a FAIL/BLOCKED verdict on this very commit was already asked about, or its automatic fix is under way
	if (/^STATUS: *(FAIL|BLOCKED)/m.test(cat(at("inbox", `${id}-review.md`))) && reviewing(id) === headOf(id)) return;
	const oroot = rootOf(id);
	say(`${id}: in review with no reviewer; launching its review again.`);
	launchReview(id, oroot);
}

/** The worker vanished with no report. Verified here, not by the caller: a live or just-started worker is never declared dead. */
function dead(id: string): void {
	if (id.endsWith(".ready")) return remove(at("panes", id)); // old spawn.sh ready signal left in panes/: not a worker
	if (!workerGone(id, D)) return; // still alive or still starting: say nothing, close nothing (callers may be stale)
	closePane(id);
	emit("worker.dead", `id=${id}`);
	const o = reviewed(id, D, root);
	if (o !== id && inReview(o)) {
		mark(o, "dead");
		if (!held(o) && reviewing(o) !== headOf(o)) { // it was reviewing an old commit
			say(`${id}: agent gone, no report; reviewing the newer commit of ${o}`);
			put(reviewFile(o), `${headOf(o)}\n`);
			launchReview(o, rootOf(o));
		} else if (decision(id, `Review of ${o} died without a report`, `Review report: ${at("inbox", `${id}.md`)}. ${unmerged}`))
			say(`${id}: agent gone, no report; ${o} is not merged, decision filed (cloz-decide list)`);
		return;
	}
	say(`${id}: agent gone, no report`);
	notifyHuman(`Worker ${id} died without a report`, "No inbox report and no agent.",
		["retry: cloz-spawn it again", "direct: do the ticket directly", "drop: abandon this ticket"]);
}

const meta = (id: string): { profile: string; skill: string } => {
	try {
		const m = JSON.parse(readFileSync(at("meta", `${id}.json`), "utf8"));
		return { profile: String(m.profile || ""), skill: String(m.skill || "") };
	} catch { return { profile: "", skill: "" }; }
};

/** The ticket of <id>: the one spawn.sh recorded, else the repo's issues/<id>.md; "" when there is none. */
function ticketOf(id: string, repo: string): string {
	const tk = cat(at("tickets", id));
	return tk.endsWith(`/issues/${id}.md`) && isFile(tk) ? tk : ticketFiles(repo, id)[0] ?? "";
}

/** A failed auto-review gets ONE automatic fix per original ticket (CLOZ_AUTO_FIX=0 disables). False = ask the human. */
function autoFix(orig: string, rep: string, note: { text: string }): boolean {
	if (process.env.CLOZ_AUTO_FIX === "0") return false;
	const tk = ticketOf(orig, root);
	if (!tk || /^Fix-of:/m.test(cat(tk))) return false; // a fix of a fix is never launched
	const { profile, skill } = meta(orig);
	if (!profile || !skill) return false;
	// One claim per ticket PATH: line 1 = report checksum + fix id (written BEFORE launching), line 2 = outcome (after).
	// The lock makes a concurrent run wait; the kernel drops it on a kill, leaving a claim with no outcome -> ask.
	mkdirSync(at("fixes"), { recursive: true });
	const lock = flock(at("fix.lock"));
	try {
		const claim = at("fixes", `${orig}-${checksum(tk).split(" ")[0]}`);
		const sum = checksum(readFileSync(rep)).replace(" ", "-");
		if (isFile(claim)) {
			const [first, outcome] = readFileSync(claim, "utf8").split("\n");
			const [old, fid] = first.split(" ");
			if (!outcome) { note.text = `Automatic fix ${fid} may already be launched (launch interrupted): check it before respawning.`; return false; }
			if (old !== sum) return false;
			say(`AUTO FIX: ${fid} already launched or queued for this report; do not start your own fix.`);
			return true;
		}
		const dir = dirname(tk);
		let nn = Math.max(0, ...readdirSync(dir).filter((n) => n.endsWith(".md")).map((n) => Number(/^\d*/.exec(n)![0])));
		let fid: string;
		// worker state is keyed by bare id: skip numbers whose fix id another feature already uses
		do fid = `${String(++nn).padStart(2, "0")}-fix-${orig.slice(orig.indexOf("-") + 1)}`;
		while (ticketFiles(dirname(dirname(dirname(dir))), fid).length);
		const fix = `${dir}/${fid}.md`;
		writeFileSync(claim, `${sum} ${fid}\n`);
		writeFileSync(fix, [`# ${fid.split("-")[0]}: Fix the review findings of ${orig}`, "", `Fix-of: ${tk}`, `Review report: ${rep}`,
			...cat(tk).split("\n").filter((l) => l.startsWith("Scope:")), "**Blocked by:** None (can start immediately)", "",
			"- [ ] Every finding in the review report is fixed, and the original ticket's criteria still hold."].map((l) => `${l}\n`).join(""));
		if (quiet(script("ticket-check.sh"), [fix], { CLOZ_ANY_TICKET: "0" }) !== 0) { remove(fix, claim); return false; }
		const oroot = rootOf(orig); // cross-project: spawn in the original's repo, state stays here
		const hadWt = isFile(at("wt", `${fid}.env`));
		// unmerged work: the fix's worktree is cut from its branch (wt.sh new reads fixof/, also when queued)
		if (inReview(orig)) put(at("fixof", fid), `${orig}\n`);
		// no pipe: a child the spawner leaves running would hold it, and our locks with it
		const rc = quiet(spawner(), [profile, skill, fid, fix], { CLOZ_ORCH_DIR: D }, oroot);
		if (rc === 0 || rc === 4) {
			appendFileSync(claim, rc === 0 ? "launched\n" : "queued\n");
			say(rc === 0 ? `AUTO FIX: launched ${fid} (${profile}) for the failed review of ${orig}; do not start your own fix.`
				: `AUTO FIX: queued ${fid} (${profile}) for the failed review of ${orig} (it launches from the queue by itself); do not start your own fix.`);
			return true;
		}
		if (rc > 128) { note.text = `Automatic fix ${fid} may already be launched (spawn killed): check it before respawning.`; return false; }
		// refused: leave nothing behind that blocks a later fix (the worktree only if this spawn made it)
		if (!hadWt && isFile(at("wt", `${fid}.env`))) wt(oroot, "drop", fid);
		remove(fix, claim, at("fixof", fid));
		return false;
	} finally { closeSync(lock); }
}

/** A worker's report: print it, gate it, commit or merge it, ask or launch what follows. */
function report(id: string): void {
	const f = at("inbox", `${id}.md`);
	if (!(statSync(f, { throwIfNoEntry: false })?.size)) throw new Exit(`${id}: no report`);
	mkdirSync(at("done"), { recursive: true });
	const ver = mtime(f);
	if (cat(at("done", id)) === ver) return;
	const bytes = readFileSync(f);
	process.stdout.write(bytes);
	if (bytes.at(-1) !== 10) say(""); // whatever follows starts on its own line
	const text = bytes.toString(), lines = text.split("\n");
	let st = reportStatus(lines.find((l) => l.startsWith("STATUS:")) ?? "");

	// Report gate: STATUS must be DONE|FAIL|BLOCKED; DONE needs an evidence line with content. Else BLOCKED by policy.
	let why = "";
	if (st === "DONE") { if (!lines.some((l) => /^(EVIDENCE|CHECKS|COMMIT):\s*\S/.test(l))) why = "DONE without evidence (EVIDENCE:/CHECKS:/COMMIT: line)"; }
	else if (st !== "FAIL" && st !== "BLOCKED") why = "missing or invalid STATUS line (DONE|FAIL|BLOCKED)";
	// Policy gate (policy-check.sh): a DONE whose diff adds a credential is blocked (nothing deleted); "note: " lines are only printed.
	let notes: string | undefined;
	if (!why && st === "DONE") {
		const check = run(script("policy-check.sh"), [id]);
		const out = check.out.split("\n");
		if (check.status === 0) {
			notes = check.out;
			for (const l of out) if (l.startsWith("note: ")) say(l);
		} else {
			why = `policy violation: ${Buffer.from(out.filter((l) => !l.startsWith("note: ")).map((l) => `${l};`).join("")).subarray(0, 300).toString()}`;
			say(check.out);
		}
	}
	// Profile's AUTO_REVIEW (unknown/missing profile = 1); CLOZ_AUTO_REVIEW=0 disables. Never for a review itself (loop guard).
	const { profile } = meta(id);
	let autoReview = true;
	if (profile) {
		const r = spawnSync(script("profiles.sh"), ["resolve", profile], { encoding: "utf8", stdio: ["ignore", "pipe", "ignore"] });
		autoReview = !/ p_auto_review=0$/m.test(r.stdout ?? "");
	}
	const orig = reviewed(id, D, root);
	const own = orig === id;
	const oroot = rootOf(orig);
	const wtEnv = () => isFile(at("wt", `${id}.env`));
	let review = "";
	// waived/<id> is spawn's record of the ticket's waiver; never for a fix, work a review was briefed on, or a report that warns of a risk.
	const waived = isFile(at("waived", id)) && !risks(text).length && !fixed(id) && !isFile(at("briefs", `${id}-review.md`));
	const wantsReview = (process.env.CLOZ_AUTO_REVIEW !== "0" && autoReview && own && !waived)
		|| isFile(reviewFile(fixed(id) ?? "")) || discarded(id, oroot) // a fix carries unapproved work: never merged unreviewed
		// Work a review was briefed on and did not approve: relaunching the ticket with auto review off does not merge it unreviewed.
		|| (own && inReview(id) && isFile(at("briefs", `${id}-review.md`)));
	// Worktree (wt.sh): a clean DONE that gets a review stays on its branch until that review says DONE; without one it is merged now.
	if (!why && st === "DONE" && wtEnv()) {
		if (wantsReview) {
			const c = commit(oroot, id);
			if (c.sha) {
				put(reviewFile(id), `${c.sha}\n`);
				review = id;
				say(`IN REVIEW: ${id} is not merged until its review says DONE; do not start its dependents.`);
			} else why = c.why;
		} else {
			const merge = wt(oroot, "merge", id);
			if (merge.status === 0) wt(oroot, "drop", id);
			else why = lastLine(merge.out);
		}
	} else if (wantsReview && !why && st === "DONE") review = id;
	// The worker's latest word: anything but a passing DONE holds work that is in review. A blocked DONE is held even with no
	// review: it is not done until merged (wt.sh merge) or a later DONE passes.
	if (own) {
		if (st === "DONE" && !why) { if (!wtEnv()) remove(reviewFile(id)); }
		else if (inReview(id)) mark(id, "held");
		else if (st === "DONE") put(reviewFile(id), `${commit(oroot, id).sha || "-"}\nheld\n`);
	}
	// A review speaks only for the commit it was briefed with: a newer DONE (or, on approval, a moved branch) is reviewed again
	// and the old verdict is dropped. Approval merges that commit, not the branch.
	let stale = false;
	if (!own && inReview(orig) && isFile(at("wt", `${orig}.env`))) {
		if (held(orig)) say(`NOT MERGED: the last report of ${orig} is not a passing DONE; its next one gets a new review.`);
		else {
			const sha = reviewing(orig);
			let now = headOf(orig), ok = !why && st === "DONE";
			if (ok && pane(orig)) {
				ok = false;
				say(`NOT MERGED: worker ${orig} is running again; its next DONE gets a new review.`);
			} else if (ok) {
				const tip = commit(oroot, orig);
				if (tip.sha) now = tip.sha;
				else { ok = false; say(`NOT MERGED: cannot read the work of ${orig}: ${tip.why}`); }
			}
			if (!pane(orig) && now !== sha) {
				stale = true;
				put(reviewFile(orig), `${now}\n`);
				review = orig;
				say(`NOT MERGED: ${orig} moved after the review started; reviewing ${now}.`);
			} else if (ok && outdated(orig, sha, oroot)) {
				say(`NOT MERGED: ${fixed(orig) ?? ""} was discarded, or has work or a report that its fix ${orig} does not carry.`);
				mark(orig, "outdated");
				decision(id, `Fix ${orig} approved, but ${fixed(orig) ?? ""} changed or was discarded since it started`, `Review report: ${f}. ${unmerged}`);
			} else if (ok) review = mergeReviewed(orig, sha, oroot) || review;
		}
	}
	if (why) {
		st = "BLOCKED";
		say(`STATUS: BLOCKED (policy: ${why})`);
		// a rejected review of unmerged work files a decision below instead
		if (own || !inReview(orig)) notifyHuman(`Worker ${id} report blocked by policy`, why);
	}
	// Jira mirror: DONE -> review, FAIL/BLOCKED -> one-line comment. Humans close.
	if (st === "DONE") {
		jira("move", id, "review", "cloz: worker DONE");
		if (!own && !stale) quiet(script("progress.sh"), [orig, "SIGO", "review OK"]); // a review's own DONE: one log line, nothing for the human
	} else {
		const note = { text: "" };
		const withNote = () => (note.text ? `. ${note.text}` : "");
		if (stale) { /* that verdict is about old work */ }
		else if (!own && inReview(orig)) { // unmerged work
			if (why) mark(orig, "rejected");
			// FAIL gets the one automatic fix, from the ticket's branch; anything else, or a second failure, asks the human
			if (!(st === "FAIL" && !why && !held(orig) && autoFix(orig, f, note)))
				decision(id, `Review of ${orig} reported ${st}`, `Review report: ${f}. ${unmerged}${withNote()}${why ? `. ${why}` : ""}`);
		} else if (why) { /* already notified */ }
		else if (!own) { // an auto-review found problems: auto-fix on FAIL, else one decision, with the review report path
			if (!(st === "FAIL" && autoFix(orig, f, note))) decision(id, `Review of ${orig} reported ${st}`, `Review report: ${f}${withNote()}`);
		} else notifyHuman(`Worker ${id} reported ${st}`, "See the report above.");
		const reason = why ? `BLOCKED (policy: ${why})` : lines.find((l) => l.startsWith("STATUS:"))?.replace(/^STATUS: */, "") ?? "";
		jira("comment", id, `cloz: worker ${reason}, see inbox report`);
	}
	try { recordUsage(id, D); } catch { /* usage dataset: best effort */ }
	const event = st === "DONE" ? "completed" : st === "FAIL" ? "failed" : "blocked";
	emit(`worker.${event}`, `id=${id}`, `status=${st}`, `reason=${why}`, `report=${f}`); // dashboard event log: once per report version
	closePane(id);
	put(at("done", id), `${ver}\n`);
	// Launched last: a re-review reuses this report's id, so its pane must already be closed.
	if (review) launchReview(review, oroot, review === id ? notes : undefined);
}

/** One finish per task at a time (a worker and its review share review/<id>). The descriptor is close-on-exec, so what stays
 * running after us does not hold the lock. */
function locked<T>(id: string, work: () => T): T {
	const key = reviewed(id, D, root);
	const queueHolds = process.env.CLOZ_FINISH_LOCK === key;
	delete process.env.CLOZ_FINISH_LOCK;
	if (queueHolds) return work();
	mkdirSync(at("locks"), { recursive: true });
	const fd = flock(at("locks", key));
	try { return work(); } finally { closeSync(fd); }
}

const arg = (v: string | undefined): string => {
	if (!v) throw new Exit("usage: finish.sh <task-id> | --dead <id> | --orphans | --orphan <id> | --accept <id> <commit> <version> | --nolaunch <review-id> <exit> | --nofix <fix-id> <why>");
	return v;
};

function command([cmd, ...argv]: string[]): void {
	try { ({ root, dir: D } = stateDir(true)); } catch (e) { throw new Exit((e as Error).message, 128); }
	// as lib.sh leaves the environment of what it starts
	const { CLOZ_HOME: h, CLOZ_ORCH_DIR: orch } = process.env;
	if (h && orch && !orch.startsWith(`${h}/`)) delete process.env.CLOZ_ORCH_DIR;
	if (process.env.CLOZ_DIR !== undefined) process.env.CLOZ_DIR = D;
	switch (cmd) {
		case "--orphans": { // crew-inbox, every 5 min
			let names: string[];
			try { names = readdirSync(at("review")); } catch { return; }
			for (const id of localeSort(names.filter((n) => !n.startsWith(".")))) {
				const theirs = cat(at("orchs", id)), mine = process.env.HERDR_PANE_ID;
				if ((theirs && mine && theirs !== mine) || !inReview(id)) continue; // another orchestrator's: its crew-inbox does it
				try { locked(id, () => orphan(id)); } catch (e) { fail(e); process.exitCode = 0; }
			}
			return;
		}
		case "--orphan": { const id = arg(argv[0]); return locked(id, () => orphan(id)); }
		case "--accept": { const id = arg(argv[0]); return locked(id, () => accept(id, argv[1] ?? "", argv[2] ?? "")); }
		case "--nolaunch": { // queue.mts could not launch a queued review. Exit 1 = no decision filed.
			const id = arg(argv[0]);
			return locked(id, () => { if (!nolaunch(id.replace(/-review$/, ""), argv[1] ?? "")) process.exitCode = 1; });
		}
		case "--nofix": { // queue.mts removed a queued automatic fix, so the ticket it fixes needs a human. Exit 1 = no decision.
			const id = arg(argv[0]);
			return locked(id, () => {
				const o = fixed(id);
				if (o === null || !inReview(o)) return;
				if (!decision(`${o}-review`, `Automatic fix of ${o} will not run`, `Review report: ${at("inbox", `${o}-review.md`)}. ${unmerged}. ${argv[1] ?? ""}`)) process.exitCode = 1;
			});
		}
		case "--dead": { const id = arg(argv[0]); return locked(id, () => dead(id)); }
		default: { const id = arg(cmd); return locked(id, () => report(id)); }
	}
}

function fail(e: unknown): void {
	const { message } = e as Error;
	// an error nobody planned for: say that nothing is approved
	process.stderr.write(e instanceof Exit ? `${message}\n` : `cloz-finish: stopped, nothing else is merged: ${message}\n`);
	process.exitCode = e instanceof Exit ? e.code : 1;
}

export function main(argv: string[]): void {
	process.stdout.on("error", () => {});
	process.stderr.on("error", () => {});
	try { command(argv); } catch (e) { fail(e); }
}
