// The life of a ticket's reports as one LangGraph graph per repo + feature + ticket (`cloz-finish --draw` shows it).
// The orchestrator launches the worker; the graph starts by waiting for its report. The work of each node is a step of
// ../finish.mts, shared with the old engine. After a kill nothing saved is run: see handle().
import { Annotation, Command, END, START, StateGraph, interrupt } from "@langchain/langgraph";
import { openSaver } from "./saver.mts";

export interface Steps {
	unhandled(id: string): string;
	gate(id: string): { st: string; why: string; notes: string | undefined; wants: boolean; orig: string; own: boolean; oroot: string };
	wtEnv(id: string): boolean;
	mergeDirect(id: string, oroot: string): string;
	keep(id: string, s: { st: string; why: string; wants: boolean; own: boolean; oroot: string }): { why: string; review: string };
	judge(id: string, s: { st: string; why: string; orig: string; oroot: string }): { stale: boolean; review: string; sha: string };
	mergeApproved(orig: string, sha: string, oroot: string): string;
	merged(orig: string): boolean;
	publish(id: string, ver: string, s: { st: string; why: string; orig: string; own: boolean; stale: boolean }): void;
	launchReview(id: string, oroot: string, notes?: string): void;
}

// Node names and state fields are saved in open threads: do not rename or remove them.
const field = <T,>() => Annotation<T>;
const State = Annotation.Root({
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
});
type S = typeof State.State;

function build(steps: Steps) {
	return new StateGraph(State)
		.addNode("wait_report", () => ({ id: interrupt<string, string>("report"), review: "", sha: "", stale: false }))
		.addNode("check_report", (s: S) => {
			const ver = steps.unhandled(s.id);
			if (!ver) return { ver }; // an answer a kill left saved, for a report already handled
			const g = steps.gate(s.id);
			return { ...g, notes: g.notes ?? null, ver };
		})
		.addNode("merge_direct", (s: S) => ({ why: steps.mergeDirect(s.id, s.oroot) }))
		.addNode("keep_work", (s: S) => steps.keep(s.id, s))
		.addNode("judge_review", (s: S) => steps.judge(s.id, s))
		.addNode("merge_approved", (s: S) => ({ review: steps.mergeApproved(s.orig, s.sha, s.oroot) || s.review }))
		.addNode("publish", (s: S) => {
			steps.publish(s.id, s.ver, s);
			return {};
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
		// only a merge ends the thread
		.addConditionalEdges("publish", (s: S) => (s.review ? "launch_review" : steps.merged(s.orig) ? END : "wait_report"),
			["launch_review", "wait_report", END])
		.addEdge("launch_review", "wait_report");
}

export async function draw(): Promise<string> {
	return (await build({} as Steps).compile().getGraphAsync()).drawMermaid();
}

/** Hand one report to the thread of its ticket. The caller holds the ticket's lock.
 * A step a kill left half done is never resumed: it would act on what it judged before the kill. The new input starts the
 * thread again, so the report (still unhandled) passes every check anew; a review left unlaunched is --orphans' to launch. */
export async function handle({ db, thread, id, steps }: { db: string; thread: string; id: string; steps: Steps }): Promise<void> {
	if (!steps.unhandled(id)) return;
	const app = build(steps).compile({ checkpointer: openSaver(db) });
	const config = { configurable: { thread_id: thread }, durability: "sync" as const };
	// always a new wait: a kill can leave another report's id saved as the answer to the old one
	await app.invoke({ id }, config);
	await app.invoke(new Command({ resume: id }), config);
}
