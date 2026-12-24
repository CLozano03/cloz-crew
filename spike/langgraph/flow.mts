// Spike: the life of a ticket (implement -> check -> review -> one fix -> merge, or ask the human) as ONE LangGraph graph.
//   flow.mts watch <ticket> <feature>     advance until it ends or asks something
//   flow.mts advance <ticket> <feature>   run every step that can run now (also the recovery command after a crash)
//   flow.mts answer <ticket> fix|accept|drop
//   flow.mts status <ticket> | draw
// Git work and launches stay in cloz's own commands (wt.sh, CLOZ_SPAWN_CMD). A step interrupted by a crash runs again from
// its start, so each step that acts looks at the world first.
import { spawnSync } from "node:child_process";
import { existsSync, mkdirSync, readFileSync, readdirSync, renameSync, rmSync, writeFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { Annotation, Command, END, START, StateGraph, interrupt } from "@langchain/langgraph";
import { workerGone } from "../../scripts/lib/shared.mts";
import { flock } from "../../scripts/lib/state.mts";
import { openSaver } from "./saver.mts";

const D = process.env.CLOZ_DIR!, scripts = process.env.CLOZ_SCRIPTS!, WT = join(scripts, "wt.sh");
const at = (...p: string[]) => join(D, ...p);
const text = (p: string) => (existsSync(p) ? readFileSync(p, "utf8") : "");
const put = (p: string, s: string) => { mkdirSync(dirname(p), { recursive: true }); writeFileSync(`${p}.tmp`, s); renameSync(`${p}.tmp`, p); };
const run = (cmd: string, ...args: string[]) => {
	const r = spawnSync(cmd, args, { encoding: "utf8" });
	return { ok: r.status === 0, code: r.status, out: (r.stdout ?? "").trim(), why: `${r.stdout ?? ""}${r.stderr ?? ""}`.trim().split("\n").at(-1) ?? "" };
};
const status = (id: string) => /^STATUS: *(\w+)/m.exec(text(at("inbox", `${id}.md`)))?.[1] ?? "";
const isAncestor = (sha: string, ref: string) => run("git", "merge-base", "--is-ancestor", sha, ref).ok;

const queued = (id: string) => {
	const q = join(process.env.CLOZ_HOME!, "queue");
	return existsSync(q) && readdirSync(q).some((f) => f.endsWith(`-${id}.json`));
};
/** Start a worker unless it is queued, running or has already reported. */
function launch(profile: string, skill: string, id: string, brief: string): string {
	if (existsSync(at("panes", id)) || status(id) || queued(id)) return "";
	if (profile === "review") process.env.CLOZ_ANY_TICKET = "1"; // its brief is no ticket: the escape finish.mts uses too
	const r = run(process.env.CLOZ_SPAWN_CMD || join(scripts, "spawn.sh"), profile, skill, id, brief);
	delete process.env.CLOZ_ANY_TICKET;
	return r.ok || r.code === 4 ? "" : `${id} could not be launched: ${r.why}`; // 4 = queued by the budget or quota gate
}
/** The worker is finished with: close its pane. */
function close(id: string): void {
	const pane = text(at("panes", id)).trim();
	if (pane) run("herdr", "pane", "close", pane);
	rmSync(at("panes", id), { force: true });
}

const State = Annotation.Root({
	ticket: Annotation<string>, feature: Annotation<string>, issues: Annotation<string>,
	work: Annotation<string>,     // whose branch this is about: the ticket, or its fix
	sha: Annotation<string>,      // the commit the review speaks for; empty = this work was never reviewed
	fix: Annotation<string>,
	verdict: Annotation<string>,
	problem: Annotation<string>,  // why the human is asked
	answer: Annotation<string>,
});
type S = typeof State.State;

const graph = new StateGraph(State)
	.addNode("launch_worker", (s: S) => ({ problem: launch("implement", "cloz-implement", s.ticket, join(s.issues, `${s.ticket}.md`)) }))
	.addNode("wait_worker", (s: S) => {
		const verdict: string = interrupt({ worker: s.ticket });
		close(s.ticket);
		return { problem: verdict === "DONE" ? "" : `${s.ticket}: ${verdict}` };
	})
	.addNode("check", (s: S) => { // a DONE needs evidence and no credential in its diff
		if (!/^(EVIDENCE|CHECKS|COMMIT):\s*\S/m.test(text(at("inbox", `${s.work}.md`)))) return { problem: `${s.work}: DONE without evidence` };
		const r = run(join(scripts, "policy-check.sh"), s.work);
		return { problem: r.ok ? "" : `${s.work}: ${r.out}` };
	})
	.addNode("commit", (s: S) => {
		const r = run(WT, "commit", s.work);
		return r.ok ? { sha: r.out.split("\n").at(-1)!, problem: "" } : { problem: r.why };
	})
	.addNode("launch_review", (s: S) => {
		const id = `${s.work}-review`, brief = at("briefs", `${id}.md`);
		if (!text(brief).includes(`Commit: ${s.sha}\n`)) { // a report about an older commit must not speak for this one
			rmSync(at("inbox", `${id}.md`), { force: true });
			const env = text(at("wt", `${s.ticket}.env`)), path = at("wt", s.work), base = /^base=(.*)$/m.exec(env)?.[1];
			put(brief, [`Review the work of task ${s.work}. Do not fix anything; report findings.`,
				`Ticket (spec is its sibling spec.md): ${join(s.issues, `${s.ticket}.md`)}`, `Worker report: ${at("inbox", `${s.work}.md`)}`,
				`Worktree: ${path}`, `Commit: ${s.sha}`,
				`Review that exact commit (git -C ${path} diff ${base} ${s.sha}) against the ticket. STATUS: DONE if OK, FAIL with findings otherwise.`, ""].join("\n"));
		}
		return { problem: launch("review", "code-review", id, brief) };
	})
	.addNode("wait_review", (s: S) => {
		const verdict: string = interrupt({ worker: `${s.work}-review` });
		close(`${s.work}-review`);
		if (verdict !== "DONE") return { verdict, problem: `review of ${s.work}: ${verdict}` };
		const tip = run(WT, "commit", s.work);
		return tip.ok ? { verdict: tip.out.split("\n").at(-1) === s.sha ? "DONE" : "MOVED" } : { verdict: "BLOCKED", problem: tip.why };
	})
	.addNode("plan_fix", (s: S) => { // saved before anything is written, so a repeated launch_fix uses the same number
		const nn = Math.max(...readdirSync(s.issues).map((n) => Number(/^\d*/.exec(n)![0]))) + 1;
		return { fix: `${String(nn).padStart(2, "0")}-fix-${s.ticket.replace(/^\d+-/, "")}` };
	})
	.addNode("launch_fix", (s: S) => {
		const file = join(s.issues, `${s.fix}.md`);
		put(at("fixof", s.fix), `${s.work}\n`); // wt.sh cuts the fix's branch from the unmerged work
		put(file, `# ${s.fix}\n\nFix-of: ${s.ticket}\nProblem: ${s.problem}\nReview report: ${at("inbox", `${s.work}-review.md`)}\n**Blocked by:** None\n\n- [ ] Every finding is fixed\n`);
		return { problem: launch("implement", "cloz-implement", s.fix, file) };
	})
	.addNode("wait_fix", (s: S) => {
		const verdict: string = interrupt({ worker: s.fix });
		close(s.fix);
		return verdict === "DONE" ? { work: s.fix, sha: "", problem: "" } : { problem: `fix ${s.fix}: ${verdict}` };
	})
	.addNode("merge", (s: S) => {
		if (!isAncestor(s.sha, `feat/${s.feature}`)) {
			const r = run(WT, "merge", s.work, s.sha);
			if (!r.ok) return { problem: r.why };
		}
		for (const id of new Set([s.work, s.ticket])) if (existsSync(at("wt", `${id}.env`))) run(WT, "drop", id);
		return { problem: "" };
	})
	.addNode("ask_human", (s: S) => ({ answer: interrupt({ question: s.problem, options: ["fix", "accept", "drop"] }) as string }))
	.addEdge(START, "launch_worker")
	.addConditionalEdges("launch_worker", (s: S) => (s.problem ? "ask_human" : "wait_worker"), ["wait_worker", "ask_human"])
	.addConditionalEdges("wait_worker", (s: S) => (s.problem ? "ask_human" : "check"), ["check", "ask_human"])
	.addConditionalEdges("check", (s: S) => (s.problem ? "ask_human" : "commit"), ["commit", "ask_human"])
	.addConditionalEdges("commit", (s: S) => (s.problem ? "ask_human" : "launch_review"), ["launch_review", "ask_human"])
	.addConditionalEdges("launch_review", (s: S) => (s.problem ? "ask_human" : "wait_review"), ["wait_review", "ask_human"])
	.addConditionalEdges("wait_review", (s: S) =>
		s.verdict === "DONE" ? "merge" : s.verdict === "MOVED" ? "commit" : s.verdict === "FAIL" && !s.fix ? "plan_fix" : "ask_human",
		["merge", "commit", "plan_fix", "ask_human"])
	.addEdge("plan_fix", "launch_fix")
	.addConditionalEdges("launch_fix", (s: S) => (s.problem ? "ask_human" : "wait_fix"), ["wait_fix", "ask_human"])
	.addConditionalEdges("wait_fix", (s: S) => (s.problem ? "ask_human" : "check"), ["check", "ask_human"])
	.addConditionalEdges("merge", (s: S) => (s.problem ? "ask_human" : END), ["ask_human", END])
	.addConditionalEdges("ask_human", (s: S) => (s.answer === "fix" ? "plan_fix" : s.answer !== "accept" ? END : s.sha ? "merge" : "commit"), ["plan_fix", "merge", "commit", END]);

const [cmd, ticket, arg] = process.argv.slice(2);
if (cmd === "draw") {
	console.log((await graph.compile().getGraphAsync()).drawMermaid());
	process.exit();
}
const app = graph.compile({ checkpointer: openSaver(at("langgraph.db")) });
const config = { configurable: { thread_id: ticket }, durability: "sync" as const };
const waiting = async () => {
	const s = await app.getState(config);
	return { s, on: s.tasks.flatMap((t) => t.interrupts).at(0)?.value as { worker?: string; question?: string } | undefined };
};

async function advance() {
	let { s, on } = await waiting();
	if (!s.createdAt) {
		const issues = join(process.cwd(), ".scratch", arg, "issues");
		await app.invoke({ ticket, feature: arg, issues, work: ticket, sha: "", fix: "", problem: "" }, config);
	// not s.next: it is empty, as if finished, when the kill landed after a step was saved but before the graph moved on
	} else if (s.tasks.length && !on) await app.invoke(null, config);
	for (;;) {
		({ on } = await waiting());
		const id = on?.worker;
		const verdict = id && (status(id) || (existsSync(at("panes", id)) && workerGone(id, D) ? "died without a report" : ""));
		if (!verdict) return;
		await app.invoke(new Command({ resume: verdict }), config);
	}
}

mkdirSync(at("locks"), { recursive: true });
flock(at("locks", `${ticket}.graph`)); // one coordinator per ticket; the kernel drops it when we exit
if (cmd === "advance") await advance();
else if (cmd === "answer") {
	if (!(await waiting()).on?.question) throw new Error(`${ticket} asks nothing`);
	await app.invoke(new Command({ resume: arg }), config);
} else if (cmd === "watch") {
	for (let seen = ""; ;) {
		await advance();
		const { s, on } = await waiting();
		const now = on?.worker ? `waiting for ${on.worker}` : on?.question ? `ASKS: ${on.question}` : "END";
		if (now !== seen) console.log(`${new Date().toTimeString().slice(0, 8)} ${ticket}: ${seen = now}`);
		if (!on?.worker) break;
		if (queued(on.worker)) run(join(scripts, "queue.sh"), "drain");
		await new Promise((r) => setTimeout(r, 3000));
	}
}
const { s, on } = await waiting();
console.log(JSON.stringify({ next: s.next, waiting: on ?? null }));
process.exit(); // the lock's descriptor and the database are ours alone
