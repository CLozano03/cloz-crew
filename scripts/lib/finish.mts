// cloz-finish (usage in ../finish.sh): everything after a worker reports. Git work (wt.sh), gates and launches stay in their
// own commands. Rule for errors: whatever cannot be read or run is never taken as approved; it throws or says "not merged".
import { spawn, spawnSync } from "node:child_process";
import { createHash } from "node:crypto";
import { appendFileSync, closeSync, existsSync, mkdirSync, readFileSync, readdirSync, realpathSync, renameSync, rmSync, statSync, writeFileSync } from "node:fs";
import { constants, homedir } from "node:os";
import { basename, dirname, join } from "node:path";
import { featureCost, runs } from "./cost.mts";
import { accepted, file as fileDecision } from "./decide.mts";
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

/** The merge turn of a feature (wt.sh turn()), held from the last check to the end of the merge. */
let inTurn: { fd: number; feature: string; after: string[][] } | undefined;
function turn<T>(id: string, work: () => T): T {
	if (!wtEnv(id)) return work();
	const { feature } = worktree(id), wait = 2 * Number(process.env.CLOZ_MERGE_TIMEOUT || 300);
	mkdirSync(at("locks"), { recursive: true });
	let fd: number;
	try { fd = flock(at("locks", `_feat-${feature}`), wait); }
	catch { throw new Exit(`cloz: the merge turn of feat/${feature} is still locked after ${wait}s; nothing merged`); }
	const mine = inTurn = { fd, feature, after: [] as string[][] };
	try { return work(); }
	finally {
		inTurn = undefined;
		closeSync(fd);
		for (const args of mine.after) jira(...args);
	}
}

/** Run with both outputs interleaved, as `out=$(cd cwd && cmd 2>&1)`. */
function run(command: string, args: string[], { cwd = "", env = {} }: { cwd?: string; env?: Record<string, string> } = {}): { out: string; status: number } {
	const r = spawnSync("bash", ["-c", 'exec 2>&1; [ -z "$1" ] || cd -- "$1" || exit 1; shift; exec "$@"', "cloz-finish", cwd, command, ...args],
		{ encoding: "utf8", env: { ...process.env, ...env }, maxBuffer: Infinity,
			// the turn goes along as fd 9: killed, we leave it held until wt.sh and its git end
			stdio: ["ignore", "pipe", "inherit", ...(inTurn ? [...Array<"ignore">(6).fill("ignore"), inTurn.fd] : [])] });
	if (r.error) throw r.error;
	return { out: r.stdout.replace(/\n+$/, ""), status: statusOf(r) };
}
/** A command whose output nobody reads. */
const quiet = (command: string, args: string[], env: Record<string, string> = {}, cwd = "") =>
	statusOf(spawnSync(command, args, { stdio: "ignore", env: { ...process.env, ...env }, cwd: cwd || undefined }));

const emit = (...args: string[]) => { spawnSync(script("emit.sh"), args, { stdio: ["ignore", "ignore", "inherit"] }); };
function jira(...args: string[]): void { // jira.sh is a no-op unless configured: do not start it just to learn that
	if (inTurn) { inTurn.after.push(args); return; } // no network inside the merge turn
	if (process.env.CLOZ_JIRA_PROJECT || existsSync(`${home}/.config/cloz/jira.conf`)) quiet(script("jira.sh"), args);
}

/** A step may run again after a kill: emit.sh and jira.sh note what they sent under this key and skip it. */
function sendOnce(key: string): void {
	mkdirSync(at("sent"), { recursive: true });
	process.env.CLOZ_ONCE = at("sent", key);
}
/** The same for a step the queue runs again, dated by the file it is about. */
const onceFor = (key: string, about: string) => {
	if (isFile(about)) sendOnce(`${key}${mtime(about)}`);
};
/** A launched worker must not inherit that key: what it sends is its own. */
const noOnce = { CLOZ_ONCE: "" };

/** git work happens in the worker's repo. */
let inGraph = ""; // the ticket whose graph is running: it marks its own thread
const wt = (oroot: string, ...args: string[]) => run(script("wt.sh"), args, { cwd: oroot, env: { CLOZ_ORCH_DIR: D, CLOZ_IN_GRAPH: inGraph, CLOZ_TURN: inTurn?.feature ?? "" } });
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

/** A report written and not handled yet: nobody has judged what it says. */
const pending = (id: string) => isFile(at("inbox", `${id}.md`)) && cat(at("done", id)) !== mtime(at("inbox", `${id}.md`));
/** The ticket this fix carries has a report not handled yet that is not a passing DONE. A passing one is no
 * reason to wait: outdated() sees whether it brought work the fix does not carry. */
const fixedFailing = (id: string) => {
	const o = fixed(id);
	if (o === null || !pending(o)) return false;
	const v = verdict(cat(at("inbox", `${o}.md`)));
	return v.st !== "DONE" || v.why !== "";
};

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
	spawnSync("bash", [script("lib/alert.sh"), title, "needs you"], { stdio: "ignore" });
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

/** Queued launches of this worker id. */
function queuedAs(id: string): string[] {
	const q = `${clozHome()}/queue`;
	let names: string[];
	try { names = readdirSync(q); } catch { return []; }
	return names.filter((n) => !n.startsWith(".") && n.endsWith(`-${id}.json`)).map((n) => `${q}/${n}`);
}

/** Queued launches of the review of <id> for this brief. */
function queued(id: string): string[] {
	let brief = at("briefs", `${id}-review.md`);
	try { brief = realpathSync(brief); } catch { /* not written yet */ }
	return queuedAs(`${id}-review`).filter((f) => {
		try { return JSON.parse(readFileSync(f, "utf8")).ticket === brief; } catch { return false; }
	});
}

/** The worker's own warnings about its work ("RISK: none" is not one). */
const risks = (report: string) => report.split("\n").filter((l) => /^RISK:\s*(?!none\W*$)\S/i.test(l));

/** The profile and skill that review this worker's work: its profile's REVIEW. */
function reviewer(id: string): string[] {
	const { profile } = meta(id);
	const r = profile ? spawnSync("bash", ["-c", 'p=$("$1" resolve "$2") && eval "$p" && printf %s "$p_review"', "cloz-finish", script("profiles.sh"), profile],
		{ encoding: "utf8", stdio: ["ignore", "pipe", "ignore"] }) : undefined;
	const words = r?.status === 0 ? r.stdout.split(/\s+/).filter(Boolean) : [];
	return words.length === 2 ? words : ["review", "code-review"];
}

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
	lines.push("If the worker report's CHECKS already show the full test suite or the full bench, do not run it again: run only the tests needed to prove a finding.");
	put(brief, lines.map((l) => `${l}\n`).join(""));
	// Unmerged work: an earlier review's report must not speak for this commit (a queued launch would leave it in place).
	const old = at("inbox", `${id}-review.md`);
	if (inReview(id) && existsSync(old)) {
		mkdirSync(at("archive"), { recursive: true });
		renameSync(old, at("archive", `${id}-review.${BigInt(Date.now()) * 1_000_000n + process.hrtime.bigint() % 1_000_000n}.md`));
		remove(at("done", `${id}-review`));
	}
	// The brief lives outside the repo so it cannot be a .scratch ticket: documented escape CLOZ_ANY_TICKET=1 (ticket-check.sh), this call only.
	// in the work's repo, as autoFix does: the start event names the project from the spawner's cwd; state stays here
	const rc = quiet(spawner(), [...reviewer(id), `${id}-review`, brief], { CLOZ_ANY_TICKET: "1", CLOZ_ORCH_DIR: D, ...noOnce }, oroot);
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
	const oroot = rootOf(id);
	const review = turn(id, () => {
		if (!inReview(id) || !isFile(at("wt", `${id}.env`))) return ""; // already merged or dropped
		const tip = commit(oroot, id), head = headOf(id);
		if (acceptable(id, sha, reportVersion, oroot, tip.sha)) return mergeReviewed(id, sha, oroot);
		put(refusal(id, sha, reportVersion), ""); // refused, not killed: never tried again
		if (tip.why) say(`NOT MERGED: cannot read the work of ${id}: ${tip.why}`);
		else say(`NOT MERGED: ${id} has newer work than the report you answered about (by hand: cloz-wt merge ${id}).`);
		if (!free(id, sha) || !tip.sha || tip.sha === sha) return "";
		put(reviewFile(id), `${tip.sha}\n`);
		return id;
	});
	if (review) launchReview(review, oroot);
}

/** Nobody works on it, and what is in review is still that commit. */
const free = (id: string, sha: string) => !pane(id) && !held(id) && headOf(id) === sha;
/** The work an accept was about is still all there is. */
const acceptable = (id: string, sha: string, reportVersion: string, oroot: string, tip = commit(oroot, id).sha) =>
	free(id, sha) && tip === sha && version(id) === reportVersion && !fixedFailing(id) && !outdated(id, sha, oroot);
const refusal = (id: string, sha: string, reportVersion: string) => at("refused", `${id}@${sha}@${reportVersion}`);

/** From --orphans: the human answered accept and finish was killed before merging. Silent unless it still applies;
 * a merge that conflicted is not tried again. */
function reaccept(id: string): void {
	if (!inReview(id) || !isFile(at("wt", `${id}.env`)) || record(id)[1] === "conflict") return;
	if (cat(at("oldwork", id)) === headOf(id)) return; // an answer the old engine got: it may have refused it
	const done = `${clozHome()}/decisions/done`;
	let names: string[];
	try { names = readdirSync(done); } catch { return; }
	const oroot = rootOf(id);
	for (const name of names) {
		const t = cat(`${done}/${name}`);
		const a = accepted(t, /^answer: (.*)$/m.exec(t)?.[1] ?? "", /^answered_by: (.*)$/m.exec(t)?.[1] ?? "");
		if (!a || a.dir !== D || a.id !== id || isFile(refusal(id, a.sha, a.version))) continue;
		if (acceptable(id, a.sha, a.version, oroot)) return accept(id, a.sha, a.version);
	}
}

/** From --orphans: a kill after a merge can leave the worktree behind (of a ticket, a fix, or the ticket it fixes).
 * Drops one whose worker reported a passing DONE and whose work is all in the feature branch. */
function sweepMerged(id: string): void {
	// a fix still in review is not merged yet (the ticket it fixes keeps its record until here)
	if (!wtEnv(id) || !isFile(at("done", id)) || pane(id) || held(id) || (fixed(id) !== null && inReview(id))) return;
	if (pending(id)) return; // its own finish comes
	// a BLOCKED or FAIL worker with no commits of its own looks merged once its branch is synced with the feature's
	const last = verdict(cat(at("inbox", `${id}.md`)));
	if (last.st !== "DONE" || last.why) return;
	// read only: unsaved work of a stopped worker is never committed here, and a dirty worktree is never dropped
	const oroot = rootOf(id), w = worktree(id), tip = run("git", ["-C", w.path, "rev-parse", "HEAD"]), dirty = run("git", ["-C", w.path, "status", "--porcelain"]);
	if (tip.status !== 0 || dirty.status !== 0 || dirty.out || tip.out === w.base || !ancestor(oroot, tip.out, `feat/${w.feature}`)) return;
	remove(reviewFile(id));
	if (wt(oroot, "drop", id).status === 0) say(`MERGED: ${id} (left over from a killed merge).`);
}

/** A worker's (the inbox also holds what others write there). */
const spawned = (id: string) => pane(id) || isFile(at("orchs", id));
/** Spawned outside herdr: the session that claimed it, as crew-inbox.ts names the claim. "" = none. */
function claimedBy(id: string): string {
	const s = statSync(at("orchs", id), { throwIfNoEntry: false });
	return s ? cat(at("orchs", `${id}.${s.mtimeMs}.claim`)) : "";
}

/** --orphan: in review, but no reviewer runs, none is queued and nobody was asked (killed before the launch, or the worker died
 * after its review ended): launch the review again (a failed launch files the decision). */
function orphan(id: string): void {
	if (!inReview(id) || !isFile(at("wt", `${id}.env`)) || record(id)[1]) return;
	if (pane(id) || pane(`${id}-review`) || queued(id).length) return;
	if (pending(id) || pending(`${id}-review`)) return; // a report not handled yet: its own finish comes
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
	if (pane(id)) sendOnce(`${id}@dead${mtime(at("panes", id))}`); // the record dates this death
	emit("worker.dead", `id=${id}`);
	// the pane record goes last, so a killed --dead is run again
	const done = () => closePane(id);
	const o = reviewed(id, D, root);
	if (o !== id && inReview(o)) {
		mark(o, "dead");
		if (!held(o) && reviewing(o) !== headOf(o)) { // it was reviewing an old commit
			say(`${id}: agent gone, no report; reviewing the newer commit of ${o}`);
			put(reviewFile(o), `${headOf(o)}\n`);
			done(); // the new review reuses this id
			launchReview(o, rootOf(o));
			return;
		}
		if (decision(id, `Review of ${o} died without a report`, `Review report: ${at("inbox", `${id}.md`)}. ${unmerged}`))
			say(`${id}: agent gone, no report; ${o} is not merged, decision filed (cloz-decide list)`);
		return done();
	}
	say(`${id}: agent gone, no report`);
	notifyHuman(`Worker ${id} died without a report`, "No inbox report and no agent.",
		["retry: cloz-spawn it again", "direct: do the ticket directly", "drop: abandon this ticket"]);
	done();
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
			// a kill left the claim open, but the launch is under way (its pane, report or queued entry says so)
			const launched = !outcome && (pane(fid) || isFile(at("inbox", `${fid}.md`)) || queuedAs(fid).length > 0);
			if (launched) appendFileSync(claim, "launched\n");
			else if (!outcome) { note.text = `Automatic fix ${fid} may already be launched (launch interrupted): check it before respawning.`; return false; }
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
			"- [ ] Every finding in the review report is fixed, and the original ticket's criteria still hold.",
			"- [ ] Your report names the root cause of each finding.",
			"- [ ] You searched for other places with the same cause and fixed those inside the original scope.",
			"- [ ] Your report says what was searched and what was left."].map((l) => `${l}\n`).join(""));
		if (quiet(script("ticket-check.sh"), [fix], { CLOZ_ANY_TICKET: "0", CLOZ_ORCH_DIR: D }) !== 0) { remove(fix, claim); return false; }
		const oroot = rootOf(orig); // cross-project: spawn in the original's repo, state stays here
		const hadWt = isFile(at("wt", `${fid}.env`));
		// unmerged work: the fix's worktree is cut from its branch (wt.sh new reads fixof/, also when queued)
		if (inReview(orig)) put(at("fixof", fid), `${orig}\n`);
		// no pipe: a child the spawner leaves running would hold it, and our locks with it
		const rc = quiet(spawner(), [profile, skill, fid, fix], { CLOZ_ORCH_DIR: D, ...noOnce }, oroot);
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

// A report is handled in the steps below, the nodes of the graph (graph/flow.mts). What one step hands the next is plain data,
// so the graph can save it.

/** The report version still to be handled; "" = already handled. */
function unhandled(id: string): string {
	const f = at("inbox", `${id}.md`);
	if (!(statSync(f, { throwIfNoEntry: false })?.size)) throw new Exit(`${id}: no report`);
	mkdirSync(at("done"), { recursive: true });
	const ver = mtime(f);
	return cat(at("done", id)) === ver ? "" : ver;
}

/** Report gate: STATUS must be DONE|FAIL|BLOCKED; DONE needs an evidence line with content. Else BLOCKED by policy. */
function verdict(text: string): { st: string; why: string } {
	const lines = text.split("\n");
	const st = reportStatus(lines.find((l) => l.startsWith("STATUS:")) ?? "");
	let why = "";
	if (st === "DONE") { if (!lines.some((l) => /^(EVIDENCE|CHECKS|COMMIT):\s*\S/.test(l))) why = "DONE without evidence (EVIDENCE:/CHECKS:/COMMIT: line)"; }
	else if (st !== "FAIL" && st !== "BLOCKED") why = "missing or invalid STATUS line (DONE|FAIL|BLOCKED)";
	return { st, why };
}

/** The ticket of a small feature whose diff risk.py does not call low: reviewed whatever its waiver says. */
function smallRisky(id: string, oroot: string): boolean {
	if (!/\/\.scratch\/small-[^/]+\/issues\//.test(cat(at("tickets", id)))) return false;
	// no worktree and no spawn snapshot, or git fails: not "low", so reviewed
	const { path, base } = wtEnv(id) ? worktree(id) : { path: oroot, base: cat(at(`base-${id}`)) };
	const r = spawnSync("bash", ["-c", 'cd -- "$1" && . "$2" && python3 "$3" "$4" "$(snap_tree)"', "cloz-finish", path, script("lib.sh"), script("risk.py"), base],
		{ encoding: "utf8", env: { ...process.env, CLOZ_ORCH_DIR: D }, stdio: ["ignore", "pipe", "ignore"] });
	return r.status !== 0 || r.stdout.trim() !== "low";
}

/** Print it, then gate it. `wants` = its work is not merged without a review. */
function gate(id: string) {
	const f = at("inbox", `${id}.md`);
	const bytes = readFileSync(f);
	process.stdout.write(bytes);
	if (bytes.at(-1) !== 10) say(""); // whatever follows starts on its own line
	let { st, why } = verdict(bytes.toString());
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
	// waived/<id> is spawn's record of the ticket's waiver; never for a fix, work a review was briefed on, or a report that warns of a risk.
	const waived = isFile(at("waived", id)) && !risks(bytes.toString()).length && !fixed(id) && !isFile(at("briefs", `${id}-review.md`));
	const wantsReview = (process.env.CLOZ_AUTO_REVIEW !== "0" && own && ((autoReview && !waived) || smallRisky(id, oroot)))
		|| isFile(reviewFile(fixed(id) ?? "")) || discarded(id, oroot) // a fix carries unapproved work: never merged unreviewed
		// Work a review was briefed on and did not approve: relaunching the ticket with auto review off does not merge it unreviewed.
		|| (own && inReview(id) && isFile(at("briefs", `${id}-review.md`)));
	return { st, why, notes, wants: wantsReview, orig, own, oroot };
}

const wtEnv = (id: string) => isFile(at("wt", `${id}.env`));

/** Why a passing DONE was not merged when its worktree went away first: there is nothing to hold. */
const GONE = "dropped (or merged by hand) while waiting to merge; nothing was merged by this report";

/** A passing DONE of a worker that gets no review: merged now. "" = merged, else why not. */
function mergeDirect(id: string, oroot: string): string {
	if (!wtEnv(id)) return "";
	const merge = wt(oroot, "merge", id);
	if (merge.status !== 0) return lastLine(merge.out);
	wt(oroot, "drop", id);
	return "";
}

/** A worker's own report: what gets a review stays on its branch until that review says DONE; anything else holds it. */
function keep(id: string, { st, why, wants, own, oroot }: { st: string; why: string; wants: boolean; own: boolean; oroot: string }) {
	let review = "";
	if (wants && !why && st === "DONE") {
		if (wtEnv(id)) {
			const c = commit(oroot, id);
			if (c.sha) {
				put(reviewFile(id), `${c.sha}\n`);
				review = id;
				say(`IN REVIEW: ${id} is not merged until its review says DONE; do not start its dependents.`);
			} else why = c.why;
		} else review = id;
	}
	// The worker's latest word: anything but a passing DONE holds work that is in review. A blocked DONE is held even with no
	// review: it is not done until merged (wt.sh merge) or a later DONE passes.
	if (own) {
		if (st === "DONE" && !why) { if (!wtEnv(id)) remove(reviewFile(id)); }
		else if (inReview(id)) mark(id, "held");
		else if (st === "DONE" && why !== GONE) put(reviewFile(id), `${commit(oroot, id).sha || "-"}\nheld\n`);
	}
	return { why, review };
}

/** A review's report on unmerged work. sha = approved, merge it; review = that work moved, review it again. */
function judge(id: string, { st, why, orig, oroot }: { st: string; why: string; orig: string; oroot: string }) {
	const f = at("inbox", `${id}.md`);
	let review = "", sha = "", stale = false;
	// A review speaks only for the commit it was briefed with: a newer DONE (or, on approval, a moved branch) is reviewed again
	// and the old verdict is dropped. Approval merges that commit, not the branch.
	if (inReview(orig) && wtEnv(orig)) { // no unmerged work: the verdict merges nothing
		if (held(orig)) say(`NOT MERGED: the last report of ${orig} is not a passing DONE; its next one gets a new review.`);
		else {
			const briefed = reviewing(orig);
			let now = headOf(orig), ok = !why && st === "DONE";
			if (ok && pane(orig)) {
				ok = false;
				say(`NOT MERGED: worker ${orig} is running again; its next DONE gets a new review.`);
			} else if (ok) {
				const tip = commit(oroot, orig);
				if (tip.sha) now = tip.sha;
				else { ok = false; say(`NOT MERGED: cannot read the work of ${orig}: ${tip.why}`); }
			}
			if (!pane(orig) && now !== briefed) {
				stale = true;
				put(reviewFile(orig), `${now}\n`);
				review = orig;
				say(`NOT MERGED: ${orig} moved after the review started; reviewing ${now}.`);
			} else if (ok && (pending(orig) || fixedFailing(orig))) {
				stale = true; // that report's own finish comes, and says whether there is something to review again
				say(`NOT MERGED: ${orig} has a report not handled yet (its own, or of the ticket it fixes).`);
			} else if (ok && outdated(orig, briefed, oroot)) {
				say(`NOT MERGED: ${fixed(orig) ?? ""} was discarded, or has work or a report that its fix ${orig} does not carry.`);
				mark(orig, "outdated");
				decision(id, `Fix ${orig} approved, but ${fixed(orig) ?? ""} changed or was discarded since it started`, `Review report: ${f}. ${unmerged}`);
			} else if (ok) sha = briefed;
		}
	}
	return { stale, review, sha };
}

/** One decision per feature once its workers cost CLOZ_FEATURE_USD (10; 0 = off). It informs: nothing is stopped. */
function costNotice(id: string): void {
	const limit = Number(process.env.CLOZ_FEATURE_USD || 10);
	if (!(limit > 0)) return;
	const all = runs(), started = JSON.parse(cat(at("meta", `${id}.json`)) || "{}").started;
	// its row has the same start; with no row, the run is dated by its start event, seconds apart
	const off = (r: { started: number }) => Math.abs(r.started - started);
	const { project = "", feature = "" } = all.filter((r) => r.id === id && off(r) <= 120).sort((a, b) => off(a) - off(b))[0] ?? {};
	if (!feature) return;
	const { usd, partial, workers } = featureCost(project, feature, all);
	if (usd === null || usd < limit) return;
	mkdirSync(`${clozHome()}/costcap`, { recursive: true });
	const asked = `${clozHome()}/costcap/${checksum(project).split(" ")[0]}-${feature}`;
	const fd = flock(`${asked}.lock`); // concurrent finishes of two tickets
	try {
		if (existsSync(asked)) return;
		fileDecision(["--from", "feature-cost", "--worker", "none", "--urgency", "whenever",
			"--title", `Feature ${feature} has cost ${partial ? "at least " : ""}${usd.toFixed(2)} $ (limit ${limit} $)`,
			"--ctx", `${workers} workers so far in ${project}. Nothing was stopped or blocked.`,
			"--opt", "keep going: no change", "--opt", "stop launching tickets: finish what runs"], D);
		put(asked, "");
	} finally { closeSync(fd); }
}

/** Ask what has to be asked, mirror, record, close the pane and mark the report handled. */
function publish(id: string, ver: string, { st, why, orig, own, stale }: { st: string; why: string; orig: string; own: boolean; stale: boolean }): void {
	const f = at("inbox", `${id}.md`), lines = readFileSync(f, "utf8").split("\n");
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
	try { costNotice(id); } catch (e) { say(`ERROR: the cost of the feature could not be checked: ${lastLine((e as Error).message)}`); }
	const event = st === "DONE" ? "completed" : st === "FAIL" ? "failed" : "blocked";
	emit(`worker.${event}`, `id=${id}`, `status=${st}`, `reason=${why}`, `report=${f}`); // dashboard event log: once per report version
	closePane(id);
	put(at("done", id), `${ver}\n`);
}

/** A worker's report, run through the LangGraph graph of its ticket. */
async function report(id: string): Promise<void> {
	const { handle } = await import("./graph/flow.mts").catch(missing);
	const ver = unhandled(id);
	if (ver) sendOnce(`${id}@${ver}`);
	const orig = reviewed(id, D, root), oroot = rootOf(orig);
	const thread = threadFor(orig, oroot);
	inGraph = orig;
	const lost = await handle({
		db: at("langgraph.db"), thread, id,
		steps: {
			unhandled, gate, wtEnv, keep, judge, publish,
			mergeDirect: (i: string, oroot: string) => turn(i, () => {
				if (!wtEnv(i)) { say(`NOT MERGED: ${i} was ${GONE}.`); return GONE; }
				if (unhandled(i) === ver) return mergeDirect(i, oroot);
				say(`NOT MERGED: ${i} reported again while waiting to merge; that report is handled next.`);
				return "";
			}),
			// judged again in the merge turn, so nothing is dropped or merged between: still that commit, nothing newer reported
			mergeApproved: (i: string, s: { st: string; why: string; orig: string; oroot: string; sha: string }) => turn(s.orig, () => {
				const v = judge(i, s);
				return v.sha === s.sha ? { review: mergeReviewed(s.orig, s.sha, s.oroot), stale: false } : { review: v.review, stale: v.stale };
			}),
			merged,
			launchReview,
		},
	});
	const asked = lostMark(thread); // the human is asked once per thread; it holds the report that was lost
	// an already handled report clears it only when it is the lost one
	if (lost === null) return cat(asked) === id ? remove(asked) : undefined;
	if (!lost) return remove(asked);
	if (!existsSync(asked)) {
		fileDecision(["--from", id, "--title", `Ticket ${orig} cannot go on`, "--ctx",
			`${lost.why}. Report not handled, nothing merged: ${at("inbox", `${id}.md`)}`,
			...(lost.restorable
				? ["--opt", `restore: put the graph's step back, then run cloz-finish ${id}`,
					"--opt", `hand: handle ${orig} yourself; nothing is merged`, "--rec", "restore"]
				: ["--opt", `hand: check the branch, then cloz-wt merge ${orig} and cloz-wt drop ${orig}`,
					"--opt", `drop: cloz-wt drop ${orig} --force, then launch it again`, "--rec", "hand"])], D);
		put(asked, id);
	}
	throw new Exit(`cloz: ${orig} cannot go on: ${lost.why}. Report not handled, nothing merged (cloz-decide list).`);
}
const merged = (orig: string) => !inReview(orig) && !wtEnv(orig);
/** Thread = repo + feature + ticket, from the ticket file the worker was launched with (tickets/ outlives the merge). */
function threadFor(orig: string, oroot: string): string {
	const featureOf = (t: string) => (t.endsWith(`/issues/${orig}.md`) ? basename(dirname(dirname(t))) : "");
	let feature = featureOf(cat(at("tickets", orig)));
	// an unreadable worktree record is the steps' to report, not a reason to stop here
	if (!feature && wtEnv(orig)) try { feature = worktree(orig).feature; } catch { /* next */ }
	feature ||= featureOf(ticketFiles(oroot, orig)[0] ?? "");
	return threadOf(oroot, feature, orig);
}
const threadOf = (oroot: string, feature: string, orig: string) => `${oroot}|${feature}|${orig}`;
const lostMark = (thread: string) => at("lost", createHash("sha256").update(thread).digest("hex"));
/** From --orphans: a kill between a merge and the save that records it leaves the thread of a merged ticket open. */
async function closeLeft(orig: string): Promise<void> {
	if (!merged(orig) || pane(orig) || pending(orig) || pending(`${orig}-review`)) return;
	const { closeDone } = await import("./graph/flow.mts").catch(missing);
	const thread = threadFor(orig, rootOf(orig));
	if (await closeDone(at("langgraph.db"), thread)) remove(lostMark(thread));
}
/** --closed, from wt.sh drop (every merge and discard ends there). */
async function closeThread(id: string, feature: string): Promise<void> {
	const { close } = await import("./graph/flow.mts").catch(missing);
	const thread = threadOf(rootOf(id), feature, id);
	await close(at("langgraph.db"), thread);
	remove(lostMark(thread));
}
const graphDir = join(import.meta.dirname, "graph");
function missing(e: NodeJS.ErrnoException): never {
	if (e.code !== "ERR_MODULE_NOT_FOUND") throw e;
	throw new Exit(`cloz: LangGraph is not installed ; run bootstrap.sh, or: npm ci --ignore-scripts --omit=dev --prefix ${graphDir}`);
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
	let later = false;
	try {
		const result = work();
		if (!(result instanceof Promise)) return result;
		later = true; // report(): hold it until the work ends
		return result.finally(() => closeSync(fd)) as T;
	} finally { if (!later) closeSync(fd); }
}

const arg = (v: string | undefined): string => {
	if (!v) throw new Exit("usage: finish.sh <task-id> | --dead <id> | --orphans | --orphan <id> | --accept <id> <commit> <version> | --nolaunch <review-id> <exit> | --nofix <fix-id> <why>");
	return v;
};

/** Once per state dir, on the first run of this engine there: work the old engine left in review is named, never taken over
 * in silence. oldwork/<id> holds its commit, so --orphans does not carry out an accept answered before the change. */
async function announceOldWork(): Promise<void> {
	const mark = at("engine-graph");
	// without LangGraph the command fails and its caller shows only the error: the notice waits
	if (existsSync(mark) || !await import("./graph/flow.mts").catch(() => null)) return;
	let ids: string[] = [];
	try { ids = localeSort(readdirSync(at("review")).filter((n) => !n.startsWith("."))); } catch { /* none */ }
	if (!existsSync(at("langgraph.db"))) for (const id of ids) {
		put(at("oldwork", id), `${headOf(id)}\n`);
		say(`OLD ENGINE WORK: ${id} is in review, not merged, from before the graph engine. Check it (cloz-status): the graph handles its next report; an accept answered earlier is not carried out, merge by hand or answer again.`);
	}
	put(mark, "");
}

async function command([cmd, ...argv]: string[]): Promise<void> {
	if (cmd === "--draw") return say(await (await import("./graph/flow.mts").catch(missing)).draw());
	try { ({ root, dir: D } = stateDir(true)); } catch (e) { throw new Exit((e as Error).message, 128); }
	// as lib.sh leaves the environment of what it starts
	const { CLOZ_HOME: h, CLOZ_ORCH_DIR: orch } = process.env;
	if (h && orch && !orch.startsWith(`${h}/`)) delete process.env.CLOZ_ORCH_DIR;
	if (process.env.CLOZ_DIR !== undefined) process.env.CLOZ_DIR = D;
	if (cmd !== "--closed") await announceOldWork(); // wt.sh drop reads none of our output
	switch (cmd) {
		case "--closed": return closeThread(arg(argv[0]), arg(argv[1])); // no lock: finish may hold it while wt.sh drop runs
		case "--orphans": { // crew-inbox, every 5 min
			await import("./graph/flow.mts").catch(missing); // said once and loud, not ticket by ticket with exit 0
			const list = (dir: string) => { try { return localeSort(readdirSync(at(dir)).filter((n) => !n.startsWith("."))); } catch { return []; } };
			const each = async (id: string, work: () => void | Promise<void>) => {
				const theirs = cat(at("orchs", id)) || claimedBy(id), mine = process.env.HERDR_PANE_ID;
				if (theirs && mine && theirs !== mine) return; // another orchestrator's: its crew-inbox does it
				try { await locked(id, work); } catch (e) { fail(e); process.exitCode = 0; }
				finally { inGraph = ""; delete process.env.CLOZ_ONCE; } // set per report: neither may speak for the next
			};
			// reports nobody finished handling: judged anew, as their first finish would
			for (const name of list("inbox")) {
				const id = name.replace(/\.md$/, "");
				if (name !== id && spawned(id) && pending(id)) await each(id, () => report(id));
			}
			for (const id of list("wt").filter((n) => n.endsWith(".env")).map((n) => n.slice(0, -4))) await each(id, () => sweepMerged(id));
			if (isFile(at("langgraph.db"))) for (const id of new Set(list("done").map((n) => reviewed(n, D, root)))) await each(id, () => closeLeft(id));
			for (const id of list("review")) if (inReview(id)) await each(id, () => { reaccept(id); orphan(id); });
			return;
		}
		case "--orphan": { const id = arg(argv[0]); return locked(id, () => orphan(id)); }
		case "--accept": { const id = arg(argv[0]); return locked(id, () => accept(id, argv[1] ?? "", argv[2] ?? "")); }
		case "--nolaunch": { // queue.mts could not launch a queued review. Exit 1 = no decision filed.
			const id = arg(argv[0]);
			return locked(id, () => {
				onceFor(`${id}@nolaunch`, at("briefs", `${id}.md`));
				if (!nolaunch(id.replace(/-review$/, ""), argv[1] ?? "")) process.exitCode = 1;
			});
		}
		case "--nofix": { // queue.mts removed a queued automatic fix, so the ticket it fixes needs a human. Exit 1 = no decision.
			const id = arg(argv[0]);
			return locked(id, () => {
				const o = fixed(id);
				if (o === null || !inReview(o)) return;
				onceFor(`${id}@nofix`, at("inbox", `${o}-review.md`));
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

export async function main(argv: string[]): Promise<void> {
	process.stdout.on("error", () => {});
	process.stderr.on("error", () => {});
	try { await command(argv); } catch (e) { fail(e); }
}
