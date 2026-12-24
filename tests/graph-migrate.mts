// What happens to a paused ticket when the graph's code changes under it? node --preserve-symlinks tests/graph-migrate.mts
import { rmSync } from "node:fs";
import { Annotation, Command, END, START, StateGraph, interrupt } from "../scripts/lib/graph/node_modules/@langchain/langgraph/dist/index.js";
import { openSaver } from "../scripts/lib/graph/saver.mts";
const db = "/tmp/migrate.db";
const Old = Annotation.Root({ log: Annotation<string[]>({ reducer: (a, b) => a.concat(b), default: () => [] }) });
const New = Annotation.Root({ ...Old.spec, risk: Annotation<string>({ reducer: (_, b) => b, default: () => "low" }), owner: Annotation<string> });
type S = { log: string[]; risk?: string; owner?: string };
const wait = (n: string) => () => ({ log: [`${n}:${interrupt("report?")}`] });
const say = (n: string) => (s: S) => ({ log: [`${n}${s.risk !== undefined || s.owner !== undefined ? `(risk=${s.risk},owner=${s.owner})` : ""}`] });
const chain = (state: typeof Old, nodes: [string, (s: never) => object][]) => {
	const g = new StateGraph(state) as any;
	for (const [n, f] of nodes) g.addNode(n, f);
	[START, ...nodes.map(([n]) => n)].forEach((n, i, a) => g.addEdge(n, a[i + 1] ?? END));
	return g.compile({ checkpointer: openSaver(db) });
};
const old: [string, any][] = [["launch", say("launch")], ["wait", wait("wait")], ["merge", say("merge")]];
const cases: Record<string, [any, [string, any][]]> = {
	"unchanged": [Old, old],
	"step added AFTER the pause": [Old, [old[0], old[1], ["security", say("security")], old[2]]],
	"step added BEFORE the pause": [Old, [old[0], ["lint", say("lint")], old[1], old[2]]],
	"state fields added": [New, old],
	"paused step RENAMED": [Old, [old[0], ["wait_review", wait("wait_review")], old[2]]],
	"paused step REMOVED": [Old, [old[0], old[2]]],
	"extra question BEFORE the one pending, same step": [Old, [old[0], ["wait", () => { const a = interrupt("new?"), b = interrupt("report?"); return { log: [`new=${a} report=${b}`] }; }], old[2]]],
};
for (const [name, [state, nodes]] of Object.entries(cases)) {
	for (const x of ["", "-wal", "-shm"]) rmSync(db + x, { force: true });
	const c = { configurable: { thread_id: "t" }, durability: "sync" };
	await chain(Old, old).invoke({ log: [] }, c);
	try {
		const g = chain(state, nodes);
		const before = await g.getState(c);
		await g.invoke(new Command({ resume: "DONE" }), c);
		const s = await g.getState(c);
		console.log(`${name}\n   sees next=${JSON.stringify(before.next)}; after DONE: ${JSON.stringify(s.values.log)} next=${JSON.stringify(s.next)}`);
	} catch (e) { console.log(`${name}\n   ERROR ${(e as Error).message.slice(0, 200)}`); }
}
