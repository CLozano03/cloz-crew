// LangGraph's SQLite checkpointer on Node's built-in SQLite: no native module to build. It only needs pragma() and transaction().
import { DatabaseSync } from "node:sqlite";
import { SqliteSaver } from "@langchain/langgraph-checkpoint-sqlite";

const tick = () => (globalThis as { crashTick?: () => void }).crashTick?.(); // tests/graph-crash.mjs: a kill can land before any save
export function openSaver(path: string): SqliteSaver {
	const db = new DatabaseSync(path, { timeout: 5000 });
	// Switching a new database to WAL says "locked" at once, without the timeout, when another ticket is doing the same.
	for (let left = 250; ; left--) {
		try { db.exec("PRAGMA journal_mode=WAL"); break; }
		catch (e) {
			if (!left || !/locked|busy/i.test((e as Error).message)) throw e;
			Atomics.wait(new Int32Array(new SharedArrayBuffer(4)), 0, 0, 20);
		}
	}
	const prepare = db.prepare.bind(db);
	const shim = Object.assign(db, {
		pragma: (p: string) => db.exec(`PRAGMA ${p}`),
		prepare: (sql: string) => {
			const st = prepare(sql), run = st.run.bind(st);
			st.run = ((...a: []) => { tick(); return run(...a); }) as typeof st.run;
			return st;
		},
		transaction: (f: (...a: unknown[]) => unknown) => (...a: unknown[]) => {
			db.exec("BEGIN IMMEDIATE");
			try { const r = f(...a); db.exec("COMMIT"); return r; } catch (e) { db.exec("ROLLBACK"); throw e; }
		},
	});
	return new SqliteSaver(shim as never);
}
