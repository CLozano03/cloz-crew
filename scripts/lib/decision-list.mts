// The rows of `cloz-decide list`, shared by cloz-decide and cloz-status.
import { spawnSync } from "node:child_process";
import { basename } from "node:path";
import { field, read } from "./state.mts";

export const curProject = (): string => {
	const r = spawnSync("git", ["rev-parse", "--show-toplevel"], { encoding: "utf8" });
	return basename(r.status === 0 ? r.stdout.trimEnd() : process.cwd());
};

export const inScope = (project: string) => (f: string) => {
	const q = field(read(f), "project");
	return project === "all" || q === "" || q === "none" || q === project;
};

/** "<urgency rank> <id> [urgency/type marks] from: title", unsorted. */
export function rankedRow(f: string): string {
	const t = read(f);
	const urgency = field(t, "urgency");
	const rank = urgency === "now" ? 1 : urgency === "today" ? 2 : 3;
	const status = field(t, "status");
	const marks = (field(t, "stale") ? " STALE" : "") + (status === "open" ? "" : ` ${status}`);
	return `${rank} ${basename(f, ".md")} [${urgency}/${field(t, "type") || "decision"}${marks}] ${field(t, "from")}: ${field(t, "title")}`;
}
