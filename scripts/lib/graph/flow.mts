// The life of a ticket's reports as one LangGraph graph per repo + feature + ticket (`cloz-finish --draw` shows it).
// The orchestrator launches the worker; the graph starts by waiting for its report. The work of each node is a step of
// ../finish.mts, shared with the old engine. After a kill nothing saved is run: see handle().
import { Annotation, Command, END, START, StateGraph, interrupt } from "@langchain/langgraph";
import contract from "./contract.json" with { type: "json" };
import { openSaver } from "./saver.mts";

export interface Steps {
	unhandled(id: string): string;
	gate(id: string): { st: string; why: string; notes: string | undefined; wants: boolean; orig: string; own: boolean; oroot: string };
	wtEnv(id: string): boolean;
	mergeDirect(id: string, oroot: string): string;
	keep(id: string, s: { st: string; why: string; wants: boolean; own: boolean; oroot: string }): { why: string; review: string };
	judge(id: string, s: { st: string; why: string; orig: string; oroot: string }): { stale: boolean; review: string; sha: string };
	mergeApproved(id: string, s: { st: string; why: string; orig: string; oroot: string; sha: string }): { review: string; stale: boolean };
	merged(orig: string): boolean;
	publish(id: string, ver: string, s: { st: string; why: string; orig: string; own: boolean; stale: boolean }): void;
	launchReview(id: string, oroot: string, notes?: string): void;
}

// Node names and state fields are saved in open threads: contract.json lists them; a new one is added there, none is renamed or removed.
const field = <T,>() => Annotation<T>;
export const State = Annotation.Root({
	id: field<string>(), // the report being handled: the ticket's, or its review's
	ver: field<string>(),
	st: field<string>(),
	why: field<string>(),
	notes: field<string | null>(),
	wants: field<boolean>(),
	orig: field<string>(),
	own: field<boolean>(),
	oroot: field<string>(),
	review: field<string>(), // the task to launch a review of
	sha: field<string>(), // the approved commit
	stale: field<boolean>(),
	graph: field<number>(), // the contract version the thread started with
	tree: field<boolean>(), // the ticket has had a worktree: without one now, its work was merged or discarded
	closed: field<boolean>(), // the only way a thread may end
});
type S = typeof State.State;

export function build(steps: Steps) {
	return new StateGraph(State)
		.addNode("wait_report", () => ({ id: interrupt<string, string>("report"), review: "", sha: "", stale: false }))
		.addNode("check_report", (s: S) => {
			const ver = steps.unhandled(s.id);
			if (!ver) return { ver }; // an answer a kill left saved, for a report already handled
			const g = steps.gate(s.id);
			return { ...g, notes: g.notes ?? null, ver, tree: s.tree || steps.wtEnv(g.orig) };
		})
		.addNode("merge_direct", (s: S) => ({ why: steps.mergeDirect(s.id, s.oroot) }))
		.addNode("keep_work", (s: S) => steps.keep(s.id, s))
		.addNode("judge_review", (s: S) => steps.judge(s.id, s))
		.addNode("merge_approved", (s: S) => steps.mergeApproved(s.id, s))
		.addNode("publish", (s: S) => {
			steps.publish(s.id, s.ver, s);
			// merged or discarded; a task that never had a worktree ends at its passing DONE
			return { closed: !s.review && steps.merged(s.orig) && (s.tree || (s.st === "DONE" && !s.why)) };
		})
		.addNode("launch_review", (s: S) => {
			steps.launchReview(s.review, s.oroot, s.review === s.id ? s.notes ?? undefined : undefined);
			return {};
		})
		.addEdge(START, "wait_report")
		.addEdge("wait_report", "check_report")
		.addConditionalEdges("check_report", (s: S) =>
			!s.ver ? "wait_report" : !s.own ? "judge_review" : !s.why && s.st === "DONE" && !s.wants && steps.wtEnv(s.id) ? "merge_direct" : "keep_work",
			["wait_report", "judge_review", "merge_direct", "keep_work"])
		.addEdge("merge_direct", "keep_work")
		.addEdge("keep_work", "publish")
		.addConditionalEdges("judge_review", (s: S) => (s.sha ? "merge_approved" : "publish"), ["merge_approved", "publish"])
		.addEdge("merge_approved", "publish")
		.addConditionalEdges("publish", (s: S) => (s.review ? "launch_review" : s.closed ? END : "wait_report"),
			["launch_review", "wait_report", END])
		.addEdge("launch_review", "wait_report");
}

export async function draw(): Promise<string> {
	return (await build({} as Steps).compile().getGraphAsync()).drawMermaid();
}

const config = (thread: string) => ({ configurable: { thread_id: thread }, durability: "sync" as const });

/** The ticket was merged or discarded outside its own graph run (--accept, cloz-wt drop, its fix's merge): mark its thread. */
export async function close(db: string, thread: string): Promise<void> {
	const saver = openSaver(db);
	if (!(await saver.getTuple(config(thread)))) return;
	await build({} as Steps).compile({ checkpointer: saver }).updateState(config(thread), { closed: true, review: "" }, "publish");
}

/** Close the thread of a ticket with no work left, if it ever had a worktree or ended at a passing DONE (as publish does). */
export async function closeDone(db: string, thread: string): Promise<boolean> {
	const saved = (await openSaver(db).getTuple(config(thread)))?.checkpoint.channel_values as Partial<S> | undefined;
	if (!saved || saved.closed || !(saved.tree || (saved.st === "DONE" && !saved.why))) return false;
	await close(db, thread);
	return true;
}

/** Why a thread cannot go on, and whether putting the graph back is enough. */
export type Lost = { why: string; restorable: boolean };

/** Hand one report to the thread of its ticket. The caller holds the ticket's lock. Returns "", why the thread cannot go on,
 * or null when the report was already handled.
 * A step a kill left half done is never resumed: it would act on what it judged before the kill. The new input starts the
 * thread again, so the report (still unhandled) passes every check anew; a review left unlaunched is --orphans' to launch. */
export async function handle({ db, thread, id, steps }: { db: string; thread: string; id: string; steps: Steps }): Promise<"" | Lost | null> {
	if (!steps.unhandled(id)) return null;
	const saver = openSaver(db);
	const app = build(steps).compile({ checkpointer: saver });
	const saved = await app.getState(config(thread)), last = await saver.getTuple(config(thread));
	if (last) {
		// LangGraph reports no next step both for a step it no longer knows and after some kills: only the saved names tell.
		const waits = Object.keys(last.checkpoint.channel_values).filter((k) => k.startsWith("branch:to:")).map((k) => k.slice("branch:to:".length));
		const gone = waits.filter((n) => !(n in app.nodes));
		if (gone.length) return { why: `its thread waits at step "${gone.join(", ")}", which the graph no longer has`, restorable: true };
		if (!waits.length && !saved.next.length && !last.pendingWrites?.length && !saved.values.closed)
			return { why: "its thread has no step left and was never merged or discarded", restorable: false };
	}
	// always a new wait: a kill can leave another report's id saved as the answer to the old one
	await app.invoke({ id, closed: false, ...(saved.values.graph ? {} : { graph: contract.version }) }, config(thread));
	const asks = (await app.getState(config(thread))).tasks.flatMap((t) => t.interrupts.map((i) => i.value));
	if (asks[0] !== "report") return { why: `the graph does not wait for the report (it asks ${JSON.stringify(asks)})`, restorable: true };
	await app.invoke(new Command({ resume: id }), config(thread));
	return "";
}
