// usage-log.sh record <id> (the dataset is described there): one row per reported worker. finish.mts calls record directly.
import { appendFileSync, mkdirSync, readFileSync } from "node:fs";
import { homedir } from "node:os";
import { dirname, join } from "node:path";
import { findWorkerSession } from "./session.mts";
import { stateDir } from "./shared.mts";

type Json = Record<string, any>;

/** The subscription windows now; nulls when unknown, undefined when usage.json does not have one window of each. */
function snap(): Json | undefined {
	let usage: Json;
	try { usage = JSON.parse(readFileSync(join(process.env.PI_CODING_AGENT_DIR || join(homedir(), ".pi/agent"), "usage.json"), "utf8")); }
	catch { return { p5h: null, p7d: null, age_s: null }; }
	const windows: Json[] = Array.isArray(usage.windows) ? usage.windows : [];
	const [h, d] = ["hour", "day"].map((w) => windows.filter((x) => new RegExp(w).test(x.label)));
	if (h.length !== 1 || d.length !== 1) return;
	return { p5h: h[0].percent ?? null, p7d: d[0].percent ?? null, age_s: Math.floor((Date.now() - usage.at) / 1000) };
}

/** The worker's own token usage, from its pi session. */
function tokens(path: string): Json {
	const a: Json[] = readFileSync(path, "utf8").split("\n").filter((l) => l.trim()).map((l) => JSON.parse(l))
		.filter((e) => e.message?.role === "assistant" && e.message.usage);
	const sum = (get: (u: Json) => number | undefined) => (a.length ? a.reduce((s, e) => s + (get(e.message.usage) ?? 0), 0) : null);
	return { calls: a.length, input: sum((u) => u.input), output: sum((u) => u.output), cache_read: sum((u) => u.cacheRead),
		cache_write: sum((u) => u.cacheWrite), cost_usd: sum((u) => u.cost?.total), model: a.at(-1)?.message.model ?? null };
}

export function record(id: string, clozDir: string): void {
	let meta: Json;
	try { meta = JSON.parse(readFileSync(join(clozDir, "meta", `${id}.json`), "utf8")); } catch { return; }
	const log = process.env.CLOZ_USAGE_LOG || join(process.env.CLOZ_HOME || join(process.env.HOME ?? homedir(), ".local/state/cloz"), "usage.jsonl");
	let rows = "";
	try { rows = readFileSync(log, "utf8"); } catch { /* first row */ }
	// already recorded: the same run, not just the same id (projects share the log, and a ticket may be relaunched)
	if (rows.split("\n").some((l) => { try { const r = JSON.parse(l); return r.id === id && r.started === meta.started; } catch { return false; } })) return;
	let tok: Json = { calls: null, input: null, output: null, cache_read: null, cache_write: null, cost_usd: null, model: null };
	if (meta.kind === "pi") {
		const before = process.env.CLOZ_DIR;
		process.env.CLOZ_DIR = clozDir; // session.mts reads it
		try {
			const session = findWorkerSession(id);
			if (session?.own && !session.stale) tok = tokens(session.path);
		} catch { /* unreadable session: the row keeps empty counts */
		} finally {
			if (before === undefined) delete process.env.CLOZ_DIR; else process.env.CLOZ_DIR = before;
		}
	}
	const end = snap();
	if (!end) return;
	const now = Math.floor(Date.now() / 1000);
	const row: Json = { ...meta, ended: now, secs: now - meta.started, end, tokens: tok };
	row.delta_5h = row.start?.p5h != null && end.p5h != null ? end.p5h - row.start.p5h : null;
	mkdirSync(dirname(log), { recursive: true });
	appendFileSync(log, `${rows && !rows.endsWith("\n") ? "\n" : ""}${JSON.stringify(row)}\n`); // never glued to a half line
}

export function main([id]: string[]): void {
	record(id, stateDir().dir);
}
