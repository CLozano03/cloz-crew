import { realpathSync } from "node:fs";
import { homedir } from "node:os";
import { basename, dirname, join, resolve, sep } from "node:path";
import { recognizeDestructiveCommands, tokenize } from "./vendor/gentle-pi/destructive-command-guard.ts";

// `rm` whose targets are all in a safe place needs no confirmation.
// Safe: inside cwd (never cwd itself), or inside an absolute root, or under a directory with a listed name.
// Configure with CLOZ_RM_SAFE (':'-separated; absolute entries are roots, others are directory names).
// `.cache` directly under home is never safe (downloaded models). Setting it replaces the default. A single plain `rm` also counts cwd as safe; a compound command never does.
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
const OPENS_BLOCK = new Set(["if", "for", "while", "until", "case", "select", "function", "{"]);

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

const commented = (text: string, index: number) => text.slice(text.lastIndexOf("\n", index - 1) + 1, index).includes("#");

/** An unbalanced quote leaves characters outside every token. */
function unbalanced(text: string, tokens = tokenize(text, false)): boolean {
	const left = [...text];
	for (const t of tokens) left.fill(" ", t.index, t.index + t.raw.length);
	return left.join("").trim() !== "";
}

/** `text` without heredoc bodies, or undefined when a `<<` that would drop lines is quoted or commented. */
function dropHeredocs(text: string): string | undefined {
	let out = "";
	let end = 0;
	for (const m of text.matchAll(HEREDOC_BODY)) {
		out += text.slice(end, m.index);
		if (unbalanced(out) || commented(out, out.length)) return undefined;
		out += m[1];
		end = m.index + m[0].length;
	}
	return out + text.slice(end);
}

export function isSafeRemoval(command: string, cwd: string, env: Record<string, string | undefined> = process.env): boolean {
	const entries = (env.CLOZ_RM_SAFE ?? DEFAULT_RM_SAFE).split(":").filter(Boolean);
	const roots = entries.filter((e) => e.startsWith("/")).map(real);
	const names = entries.filter((e) => !e.startsWith("/"));
	const base = real(cwd);
	const models = real(join(env.HOME || homedir(), ".cache"));
	const kept = (p: string) => p === models || within(p, models);
	if (!PLAIN_RM.test(command)) return compoundSafe(command, base, roots, names, kept, env);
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
		if (p === base || kept(p)) return false;
		return [base, ...roots].some((r) => within(p, r)) || p.split(sep).some((c) => names.includes(c));
	});
}

/** Every destructive part is an `rm` whose targets are all temporary or regenerable. cwd alone is not safe here. */
function compoundSafe(command: string, cwd: string, roots: string[], names: string[], kept: (p: string) => boolean, env: Record<string, string | undefined>): boolean {
	if (recognizeDestructiveCommands(command).some((m) => m.kind !== "filesystem")) return false;
	const text = dropHeredocs(command.replace(HARMLESS_REDIRECT, " "))?.replace(MKTEMP, MADE);
	if (text === undefined) return false;
	const tokens = tokenize(text, false);
	if (unbalanced(text, tokens)) return false;

	const segments: { words: typeof tokens; sequential: boolean }[] = [];
	for (let start = 0, end = 0; end <= tokens.length; end++) {
		if (end < tokens.length && !tokens[end].operator) continue;
		const words = tokens.slice(start, end);
		while (words.length && RESERVED.has(words[0].raw)) words.shift();
		const plain = words.length === end - start;
		if (words.length) segments.push({ words, sequential: plain && SEQUENTIAL.has(tokens[start - 1]?.raw) && SEQUENTIAL.has(tokens[end]?.raw) });
		start = end + 1;
	}

	// Every directory a relative target may be in: each `cd` may or may not have run. Undefined: unknown.
	let dirs: string[] | undefined = [cwd];
	const moves = segments.filter((s) => s.words.some((w) => ["cd", "pushd", "popd"].includes(w.value)));
	for (const { words: [head, to, ...more] } of moves) {
		if (!dirs || !["cd", "pushd"].includes(head.value) || !to || more.length || /^[-~]|[$`*?[{<>]/.test(to.value) || dirs.length > 32) dirs = undefined;
		else dirs = [...new Set([...dirs, ...dirs.map((d) => resolve(d, to.value))])];
	}
	const sources = segments.some((s) => ["source", "."].includes(s.words.find((w) => !["if", "elif", "while", "until"].includes(w.raw))?.value ?? ""));
	// Top level, before any and/or, pipe, block or subshell, and not in a comment.
	const surelyRuns = (index: number) => !commented(text, index) &&
		tokens.every((t) => t.index >= index || (t.operator ? t.raw === ";" || t.raw === "\n" : !OPENS_BLOCK.has(t.raw)));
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
		// A relative target is safe only by its name, in every directory a `cd` may leave it.
		const relative = !t.startsWith("/");
		if (relative && (!regenerable(t) || !dirs)) return false;
		return (relative ? dirs! : [cwd]).every((d) => {
			const p = real(resolve(d, t));
			return !kept(p) && (strictlyInRoot(p) || regenerable(p));
		});
	};
	// Values of `name`, or undefined unless every mention of it is a reference or a temporary assignment.
	const valuesOf = (name: string, before: number, mustRun: boolean) => {
		const values: string[] = [];
		let ran = false;
		let mentions = 0;
		for (const { words, sequential } of segments) {
			const assigns = words[0].value === "export" ? words.slice(1) : words;
			if (!sequential || !assigns.every((w) => /^\w+=/.test(w.raw))) continue;
			for (const w of assigns) {
				if (!w.value.startsWith(`${name}=`)) continue;
				const v = w.value.slice(name.length + 1);
				if (v !== MADE && !(/^\/[\w.\/-]+$/.test(v) && !v.split("/").includes("..") && strictlyInRoot(real(v)))) return undefined;
				if (w.index < before) {
					values.push(v);
					ran ||= surelyRuns(w.index);
				}
				mentions++;
			}
		}
		const all = text.match(new RegExp(`(?<![\\w$-])(?<!\\$\\{)${name}(?![\\w-])`, "g"))?.length ?? 0;
		return all === mentions && values.length && (ran || !mustRun) ? values : undefined;
	};
	const safeTarget = ({ raw, value, index }: (typeof tokens)[number]) => {
		if (raw.includes("\\") || (raw.includes("'") && raw.includes("$"))) return false;
		const ref = value.match(/^\$(?:\{([A-Za-z_]\w*)\}|([A-Za-z_]\w*))(\/[^$]*)?$/);
		if (!ref) return safePath(value);
		const name = ref[1] ?? ref[2];
		if (sources || env[name] !== undefined) return false;
		const values = valuesOf(name, index, ref[3] !== undefined);
		if (!values || (values.includes(MADE) && /\bTMPDIR=/.test(text))) return false;
		return values.every((v) => safePath((v === MADE ? `/tmp/${MADE}` : v) + (ref[3] ?? "")));
	};

	let judged = 0;
	for (const { words } of segments) {
		const [head, ...args] = words;
		const name = basename(head.value);
		if (words.some((w) => /(^|\/)(eval|xargs)$/.test(w.value) || w.value === "-delete")) return false;
		// Links and moves change where a later target really is.
		if (words.some((w) => /(^|\/)(ln|link|mv)$/.test(w.value)) || (name === "cp" && args.some((a) => /^-[a-zA-Z]*[sl]|^--(symbolic-)?link/.test(a.value)))) return false;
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
