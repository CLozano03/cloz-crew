// What the workers of a feature cost: the rows of usage.jsonl joined to the worker.started events that say project and feature.
// Shared by cloz-status and cloz-finish. Missing, unreadable or half-written logs count as no rows.
import { spawnSync } from "node:child_process";
import { readFileSync } from "node:fs";
import { homedir } from "node:os";
import { dirname, join } from "node:path";

type Json = Record<string, any>;

const home = () => process.env.CLOZ_HOME || join(process.env.HOME ?? homedir(), ".local/state/cloz");

function rows(path: string): Json[] {
	let text: string;
	try { text = readFileSync(path, "utf8"); } catch { return []; }
	return text.split("\n").flatMap((l) => { try { const r = JSON.parse(l); return typeof r?.id === "string" ? [r] : []; } catch { return []; } });
}

/** The main checkout of the repo of <dir>, as emit.sh records it. */
export function projectOf(dir: string): string {
	const git = spawnSync("git", ["-C", dir, "rev-parse", "--path-format=absolute", "--git-common-dir"], { encoding: "utf8" });
	return git.status === 0 ? dirname(git.stdout.replace(/\n$/, "")) : "";
}

export const featureOfPath = (path: string): string => /(?:^|\/)\.scratch\/([^/]+)\/(?:.*\/)?issues(?:\/|$)/s.exec(path)?.[1] ?? "";

export interface Run { id: string; started: number; project: string; feature: string; usd: number | null }

/** Every run: each cost row with the project and feature of its start, then each start with no row (usd null). */
export function runs(): Run[] {
	const starts = new Map<string, Json[]>();
	for (const e of rows(process.env.CLOZ_EVENTS || join(home(), "events.jsonl"))) {
		if (e.type !== "worker.started") continue;
		const list = starts.get(e.id);
		if (list) list.push(e); else starts.set(e.id, [e]);
	}
	const own = (e: Json): string => String(e.feature || featureOfPath(String(e.ticket ?? "")));
	const featureOf = (e: Json): string => {
		if (own(e) || !e.id.endsWith("-review")) return own(e);
		// a review's start names no feature: it is that of the ticket's latest start before it
		let base: Json | undefined;
		for (const s of starts.get(e.id.slice(0, -"-review".length)) ?? []) {
			if (s.project === e.project && s.ts <= e.ts && !(s.ts < base?.ts)) base = s;
		}
		return base ? own(base) : "";
	};
	const run = (e: Json, id: string, started: number, usd: number | null): Run => ({ id, started, project: String(e.project), feature: featureOf(e), usd });
	const logged = new Set<Json>();
	const costed = rows(process.env.CLOZ_USAGE_LOG || join(home(), "usage.jsonl")).flatMap((u) => {
		// ids repeat across projects and features: the start time tells them apart (as score.py)
		let near: Json | undefined;
		for (const e of starts.get(u.id) ?? []) if (!near || Math.abs(e.ts - u.started) < Math.abs(near.ts - u.started)) near = e;
		if (!near || !(Math.abs(near.ts - u.started) <= 120)) return [];
		logged.add(near);
		const usd = u.tokens?.cost_usd;
		return [run(near, u.id, u.started, typeof usd === "number" ? usd : null)];
	});
	// running, dead, killed or never recorded: its cost is unknown, not zero
	return costed.concat([...starts.values()].flat().filter((e) => !logged.has(e)).map((e) => run(e, e.id, e.ts, null)));
}

/** usd null = no known cost; partial = some run has none, so usd is a lower bound. */
export function featureCost(project: string, feature: string, all: Run[] = runs()): { usd: number | null; partial: boolean; workers: number } {
	const mine = all.filter((r) => feature && r.project === project && r.feature === feature);
	const known = mine.flatMap((r) => (r.usd === null ? [] : [r.usd]));
	return { usd: known.length ? known.reduce((a, b) => a + b, 0) : null, partial: known.length < mine.length, workers: mine.length };
}
