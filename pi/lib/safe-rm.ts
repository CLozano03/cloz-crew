import { realpathSync } from "node:fs";
import { basename, dirname, join, resolve, sep } from "node:path";
import { recognizeDestructiveCommands, tokenize } from "./vendor/gentle-pi/destructive-command-guard.ts";

// `rm` whose targets are all in a safe place needs no confirmation.
// Safe: inside cwd (never cwd itself), or inside an absolute root, or under a directory with a listed name.
// Configure with CLOZ_RM_SAFE (':'-separated; absolute entries are roots, others are directory names).
// Setting it replaces the default. A single plain `rm` also counts cwd as safe; a compound command never does.
export const DEFAULT_RM_SAFE = "/tmp:/var/tmp:/dev/shm:node_modules:dist:build:.vite:.cache:coverage:__pycache__:test-results:playwright-report";

// Only plain words: no quotes, expansions, globs, separators, redirections or escapes.
const PLAIN_RM = /^\s*rm(?:[ \t]+[^\s;&|<>`$()\\'"*?\[\]{}~!#]+)+\s*$/;

// Compound commands (see compoundSafe). Anything not understood asks.
const RM_WORD = /(?<![\w.-])rm(?![\w.-])/g; // every one in the text must be an `rm` we judged
const MKTEMP = /("?)\$\(mktemp(?: +(?:-[dqt]+|\/(?:tmp|var\/tmp|dev\/shm)\/[\w.\/-]+))*\)\1/g;
const HARMLESS_REDIRECT = /(?:\d?>&\d|(?:\d|&)?>>? *\/dev\/null)(?![\w\/.])/g;
// Bodies are data: an `rm` written in one still fails the RM_WORD count.
const HEREDOC_BODY = /(<<-?[ \t]*(['"]?)([A-Za-z_]\w*)\2[^\n]*\n)[\s\S]*?\n\3(?=\n|$)/g;
const RESERVED = new Set(["then", "else", "do", "{", "!"]);
const SEQUENTIAL = new Set([undefined, ";", "&&", "\n"]);
const MADE = "__mktemp__";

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
	const entries = (env.CLOZ_RM_SAFE ?? DEFAULT_RM_SAFE).split(":").filter(Boolean);
	const roots = entries.filter((e) => e.startsWith("/")).map(real);
	const names = entries.filter((e) => !e.startsWith("/"));
	const base = real(cwd);
	if (!PLAIN_RM.test(command)) return compoundSafe(command, base, roots, names);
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
	return targets.every((t) => {
		const p = real(resolve(base, t));
		if (p === base) return false;
		return [base, ...roots].some((r) => within(p, r)) || p.split(sep).some((c) => names.includes(c));
	});
}

/** Every destructive part is an `rm` whose targets are all temporary or regenerable. cwd alone is not safe here. */
function compoundSafe(command: string, cwd: string, roots: string[], names: string[]): boolean {
	if (recognizeDestructiveCommands(command).some((m) => m.kind !== "filesystem")) return false;
	const text = command.replace(HARMLESS_REDIRECT, " ").replace(HEREDOC_BODY, "$1").replace(MKTEMP, MADE);
	const tokens = tokenize(text, false);
	// An unbalanced quote leaves characters outside every token.
	const left = [...text];
	for (const t of tokens) left.fill(" ", t.index, t.index + t.raw.length);
	if (left.join("").trim()) return false;

	const segments: { words: typeof tokens; sequential: boolean }[] = [];
	for (let start = 0, end = 0; end <= tokens.length; end++) {
		if (end < tokens.length && !tokens[end].operator) continue;
		const words = tokens.slice(start, end);
		while (words.length && RESERVED.has(words[0].raw)) words.shift();
		const plain = words.length === end - start;
		if (words.length) segments.push({ words, sequential: plain && SEQUENTIAL.has(tokens[start - 1]?.raw) && SEQUENTIAL.has(tokens[end]?.raw) });
		start = end + 1;
	}

	const movesDir = segments.some((s) => ["cd", "pushd"].includes(s.words[0].value));
	const strictlyInRoot = (p: string) => roots.some((r) => p !== r && within(p, r));
	const regenerable = (p: string) => p.split(sep).some((c) => names.includes(c));
	const safePath = (t: string) => {
		if (t.startsWith("~") || /[$`{}]/.test(t) || t.split("/").includes("..")) return false;
		const glob = t.search(/[*?[]/);
		if (glob >= 0) {
			// Only under a temporary root, and never "everything in it": the name must start literally.
			if (!t.startsWith("/")) return false;
			const dir = real(t.slice(0, t.lastIndexOf("/", glob) + 1));
			return strictlyInRoot(dir) || (roots.includes(dir) && /^\w/.test(t.slice(t.lastIndexOf("/", glob) + 1)));
		}
		// A relative target is safe only by its name; where a `cd` leaves it is unknown.
		if (!t.startsWith("/")) {
			if (!regenerable(t)) return false;
			if (movesDir) return true;
		}
		const p = real(resolve(cwd, t));
		return strictlyInRoot(p) || regenerable(p);
	};
	// Values of `name`, or undefined unless every mention of it is a reference or a temporary assignment.
	const valuesOf = (name: string, before: number) => {
		const values: string[] = [];
		let mentions = 0;
		for (const { words, sequential } of segments) {
			const assigns = words[0].value === "export" ? words.slice(1) : words;
			if (!sequential || !assigns.every((w) => /^\w+=/.test(w.raw))) continue;
			for (const w of assigns) {
				if (!w.value.startsWith(`${name}=`)) continue;
				const v = w.value.slice(name.length + 1);
				if (v !== MADE && !(/^\/[\w.\/-]+$/.test(v) && !v.split("/").includes("..") && strictlyInRoot(real(v)))) return undefined;
				if (w.index < before) values.push(v);
				mentions++;
			}
		}
		const all = text.match(new RegExp(`(?<![\\w$-])(?<!\\$\\{)${name}(?![\\w-])`, "g"))?.length ?? 0;
		return all === mentions && values.length ? values : undefined;
	};
	const safeTarget = ({ raw, value, index }: (typeof tokens)[number]) => {
		if (raw.includes("\\") || (raw.includes("'") && raw.includes("$"))) return false;
		const ref = value.match(/^\$(?:\{([A-Za-z_]\w*)\}|([A-Za-z_]\w*))(\/[^$]*)?$/);
		if (!ref) return safePath(value);
		const values = valuesOf(ref[1] ?? ref[2], index);
		if (!values || (values.includes(MADE) && /\bTMPDIR=/.test(text))) return false;
		return values.every((v) => safePath((v === MADE ? `/tmp/${MADE}` : v) + (ref[3] ?? "")));
	};

	let judged = 0;
	for (const { words } of segments) {
		const [head, ...args] = words;
		const name = basename(head.value);
		if (words.some((w) => /(^|\/)(eval|xargs)$/.test(w.value) || w.value === "-delete")) return false;
		// A shell is fine only when it runs a script file.
		if (/^(sh|bash|zsh|dash)$/.test(name) && (!args[0] || /^[-<]/.test(args[0].value) || args.some((a) => a.raw.startsWith("<")))) return false;
		if (name !== "rm") continue;
		judged++;
		let options = true;
		let targets = 0;
		for (const arg of args) {
			if (options && arg.value === "--") options = false;
			else if (options && arg.value.startsWith("-")) {
				if (arg.value === "--no-preserve-root") return false;
			} else {
				if (/[<>]/.test(arg.raw) || !safeTarget(arg)) return false;
				targets++;
			}
		}
		if (!targets) return false;
	}
	return judged > 0 && judged === (command.match(RM_WORD)?.length ?? 0);
}
