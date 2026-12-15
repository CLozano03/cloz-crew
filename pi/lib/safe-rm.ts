import { realpathSync } from "node:fs";
import { basename, dirname, join, resolve, sep } from "node:path";

// `rm` whose targets are all in a safe place needs no confirmation.
// Safe: inside cwd (never cwd itself), or inside an absolute root, or under a directory with a listed name.
// Configure with CLOZ_RM_SAFE (':'-separated; absolute entries are roots, others are directory names).
// Default: /tmp:node_modules:dist:build. Setting it replaces the default; cwd is always safe.
export const DEFAULT_RM_SAFE = "/tmp:node_modules:dist:build";

// Only plain words: no quotes, expansions, globs, separators, redirections or escapes.
const PLAIN_RM = /^\s*rm(?:\s+[^\s;&|<>`$()\\'"*?\[\]{}~!#]+)+\s*$/;

/** Resolves symlinks in the deepest existing part of `p`, so a link to outside is seen as outside. */
function real(p: string): string {
	const rest: string[] = [];
	for (let cur = p; ; cur = dirname(cur)) {
		try {
			return join(realpathSync(cur), ...rest.reverse());
		} catch {
			if (dirname(cur) === cur) return p;
			rest.push(basename(cur));
		}
	}
}

const within = (p: string, root: string) => p.startsWith(root.endsWith(sep) ? root : root + sep);

export function isSafeRemoval(command: string, cwd: string, env: Record<string, string | undefined> = process.env): boolean {
	if (!PLAIN_RM.test(command)) return false;
	const words = command.trim().split(/\s+/).slice(1);
	const targets: string[] = [];
	let options = true;
	for (const w of words) {
		if (options && w === "--") options = false;
		else if (options && w.startsWith("-")) {
			if (w === "--no-preserve-root") return false;
		} else targets.push(w);
	}
	if (targets.length === 0) return false;
	const entries = (env.CLOZ_RM_SAFE ?? DEFAULT_RM_SAFE).split(":").filter(Boolean);
	const roots = [real(cwd), ...entries.filter((e) => e.startsWith("/")).map(real)];
	const names = entries.filter((e) => !e.startsWith("/"));
	const base = real(cwd);
	return targets.every((t) => {
		const p = real(resolve(base, t));
		if (p === base) return false;
		return roots.some((r) => within(p, r)) || p.split(sep).some((c) => names.includes(c));
	});
}
