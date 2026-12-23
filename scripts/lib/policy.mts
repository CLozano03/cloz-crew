// cloz-policy-check (usage in ../policy-check.sh). CLOZ_DIR and root come from lib.sh through the launcher.
// Never clean by mistake: whatever cannot be read, compiled or asked to git is printed and blocks (exit 7).
import { spawn, spawnSync } from "node:child_process";
import { existsSync, mkdtempSync, readFileSync, readdirSync, rmSync, statSync } from "node:fs";
import { homedir, tmpdir } from "node:os";
import { basename, dirname, join } from "node:path";
import { runInNewContext } from "node:vm";
import { ere } from "./ere.mts";
import { judgedLines } from "./heredoc.mts";
import { findWorkerSession } from "./session.mts";
import { localeSort } from "./state.mts";

const lib = import.meta.dirname;
const scripts = dirname(lib);
const id = process.argv[2];
const clozDir = process.env.CLOZ_DIR!;
let blocked = false;
const out: string[] = []; // hits, printed even when a later step throws
const flush = () => { for (const l of out.splice(0)) console.log(l); };
// a backtracking pattern on a long line can run for minutes: past the limit it throws, which blocks
const bounded = (run: () => void) => { runInNewContext("run()", { run }, { timeout: 5000 }); };

interface Rule { name: string; level: boolean; use: string; description: string; patterns: RegExp[] }

const isFile = (path: string) => statSync(path, { throwIfNoEntry: false })?.isFile() ?? false;
const slurp = (path: string) => readFileSync(path, "utf8").replaceAll("\0", "");
const lines = (text: string) => (text === "" ? [] : text.replace(/\n$/, "").split("\n"));

function bash(program: string, args: string[]): string[] {
	const r = spawnSync("bash", ["-c", program, "cloz-policy-check", ...args], { encoding: "utf8", maxBuffer: Infinity });
	if (r.status !== 0) throw new Error(`bash: ${r.stderr.trim() || `exit ${r.status}`}`);
	return r.stdout.split("\0");
}

function loadRules(dir: string): Map<string, Rule> {
	const rules = new Map<string, Rule>();
	const fail = (name: string, why: string) => { console.log(`${name}: rule: ${why}`); blocked = true; };
	let files: string[] = [];
	try { files = localeSort(readdirSync(dir).filter((n) => n.endsWith(".rule") && !n.startsWith("."))); } catch (e) { fail("rules", (e as Error).message); return rules; }
	if (files.length === 0) fail("rules", `no *.rule file in ${dir}`);
	for (const file of files) {
		const name = basename(file, ".rule");
		let text: string[];
		try { text = lines(slurp(join(dir, file))); } catch (e) { fail(name, `unreadable: ${(e as Error).message}`); continue; }
		const rule: Rule = { name, level: text.some((l) => /^level: *warn *$/.test(l)), use: "", description: "", patterns: [] };
		rule.use = text.map((l) => /^use: *(match|word) *$/.exec(l)?.[1]).find(Boolean) ?? ""; // none = the whole command
		rule.description = text.find((l) => l.startsWith("description:"))?.replace(/^description: */, "") ?? "";
		let declared = 0;
		for (const line of text) {
			if (!/^\s*pattern\b/i.test(line)) continue;
			declared++;
			const p = /^pattern: *(.*)$/s.exec(line)?.[1];
			try {
				if (p === undefined) throw new Error("a pattern line must start with 'pattern:'");
				rule.patterns.push(ere(p));
			} catch (e) { fail(name, `bad pattern (${line}): ${(e as Error).message}`); }
		}
		if (declared === 0) fail(name, "no 'pattern:' line");
		rules.set(name, rule);
	}
	return rules;
}

// shortcut: splits inside quotes too and sees one line only (no `\` continuations, no multi-line key bodies)
const SEPARATOR = /;|&&|\|\|?/;

/** What each match on a line uses; only an equal one removed from the same file excuses it (`use:` in rules/README.md). */
function uses(rule: Rule, line: string): string[] {
	return rule.patterns.flatMap((p) => [...line.matchAll(new RegExp(p, `${p.flags}g`))].map((m) => {
		const rest = line.slice(m.index + m[0].length);
		if (rule.use === "match") return m[0] + /^[\w+/=\\-]*/.exec(rest)![0];
		// the whole prefix: an earlier command (comment, cd, variable) can change what the match does
		// the only thing ignored is one leading `rc=0;` (4612959 added it to a moved line); any other number can pick the target
		const before = line.slice(0, m.index).replace(/^\s*rc=0;/, "");
		let after = rest.split(SEPARATOR)[0];
		if (rule.use === "word") after = /^\s*\S*/.exec(after)![0].replace(/[,.:]+$/, "");
		return [before.trim(), m[0].trim(), after.trim()].join("\0");
	}));
}

/** A `Scope:` entry as a shell `case` pattern: the path itself or anything under it; `*` and `?` stay inside one directory. */
function scopeMatcher(entry: string): RegExp {
	const src = entry.replace(/\/$/, "").replace(/\[!?\^?\]?[^\]]*\]|\*|\?|[\s\S]/g, (t) =>
		t === "*" ? "[^/]*" : t === "?" ? "[^/]" : t.length > 1 ? t.replace(/^\[!/, "[^") : t.replace(/[\\^$.|+()[\]{}]/, "\\$&"));
	return new RegExp(`^(?:${src})(?:/[^]*)?$`);
}

function main(): void {
	const rulesDir = process.env.CLOZ_RULES || join(scripts, "../rules");
	const rootFile = join(clozDir, "roots", id);
	const repo = existsSync(rootFile) ? slurp(rootFile).replace(/\n+$/, "") : process.env.root!;
	const wtenv = join(clozDir, "wt", `${id}.env`);
	const hasWt = existsSync(wtenv);
	// wt.sh writes it for the shell, so the shell reads it
	const [wtBase, wtPath] = hasWt ? bash('. "$1"; printf \'%s\\0%s\' "$base" "$path"', [wtenv]) : ["", ""];
	const explicit = process.env.CLOZ_BASE || "";
	let base = explicit || (hasWt ? wtBase : "HEAD"); // worker worktree: its diff starts where its branch was cut
	const snap = join(clozDir, `base-${id}`);
	const useSnap = !explicit && !hasWt && existsSync(snap) && statSync(snap).size > 0; // no worktree: diff starts at the spawn-time snapshot
	if (useSnap) base = slurp(snap).replace(/\n+$/, "");

	const rules = loadRules(rulesDir);
	const hit = (name: string, where: string, text: string) => {
		const warn = rules.get(name)?.level ?? false;
		out.push(`${warn ? "warn: " : ""}${name}: ${where}: ${text}`);
		if (!warn) blocked = true;
	};

	const cwd = (hasWt && wtPath) || repo; // the worker's own worktree when it has one
	const env = { ...process.env };
	const git = (...args: string[]): string => {
		const r = spawnSync("git", ["-c", "core.quotePath=false", ...args], { cwd: cwd || undefined, env, encoding: "utf8", maxBuffer: Infinity });
		if (!cwd || r.status !== 0) throw new Error(`git ${args.join(" ")} (in ${cwd || "?"}): ${(r.stderr ?? "").trim() || r.error?.message || "failed"}`);
		return r.stdout;
	};
	const names = (text: string) => text.split("\0").filter(Boolean);

	// snapshot mode: a temp index holding the current tree, so new files diff against the snapshot and spawn-time untracked ones drop out
	const tmp = useSnap ? mkdtempSync(join(tmpdir(), "cloz-policy-")) : "";
	let files: string[], tracked: Set<string>, diff: string;
	const scanned = (f: string) => !/^(rules|tests|\.scratch|\.pi)\//.test(f);
	try {
		// a repo with no commit yet has no HEAD: everything in it is new
		const unborn = spawnSync("git", ["rev-parse", "-q", "--verify", "HEAD"], { cwd: cwd || undefined }).status === 1;
		if (unborn && base === "HEAD") base = git("hash-object", "-t", "tree", "/dev/null").trim();
		if (useSnap) { env.GIT_INDEX_FILE = join(tmp, "index"); if (!unborn) git("read-tree", "HEAD"); git("add", "-A"); }
		files = [...new Set(localeSort([...names(git("diff", "--name-only", "-z", base, "--")), ...names(git("ls-files", "-z", "--others", "--exclude-standard"))]))];
		tracked = new Set(names(git("ls-files", "-z")));
		diff = git("diff", "-U0", "--no-renames", "--no-color", "--no-ext-diff", "--no-textconv", base, "--", ".", ...["rules", "tests", ".scratch", ".pi"].map((d) => `:(exclude,glob)${d}/**`));
	} finally { if (tmp) rmSync(tmp, { recursive: true, force: true }); }
	const scan = files.filter(scanned);

	// Report text is scanned only for editing profiles (TOOLS has edit); read-only ones (review, explore...) may quote rule phrases.
	// Unknown profile (no meta) = editing, as before.
	let profile = "";
	try { profile = JSON.parse(slurp(join(clozDir, "meta", `${id}.json`))).profile || ""; } catch { /* no meta */ }
	let readOnly = false;
	if (profile) {
		const [tools] = bash('if pt=$("$1" resolve "$2" 2>/dev/null); then eval "$pt"; printf %s ",$p_tools,"; fi', [join(scripts, "profiles.sh"), profile]);
		readOnly = tools !== "" && !tools.includes(",edit,");
	}

	const text: [where: string, line: string, file?: string][] = []; // file: diff header of an added line
	const removed: [line: string, file: string][] = [];
	const untab = (line: string) => line.replace(/^\t+|\t+$/g, "");
	const add = (where: string, line: string, file?: string) => text.push([where, untab(line), file]);
	const report = join(clozDir, "inbox", `${id}.md`);
	if (!readOnly && isFile(report)) for (const l of lines(slurp(report))) add("report", l);
	for (const f of scan) add("diff", `FILE: ${f}`);
	let prefix = 0; // columns of +/- in the current hunk; 0 = in a file header
	let file = "";
	for (const l of lines(diff)) {
		if (l.startsWith("diff ")) { prefix = 0; file = l; }
		else if (l.startsWith("@@")) prefix = /^@+/.exec(l)![0].length - 1;
		else if (prefix && l.slice(0, prefix).includes("+")) add("diff", l.slice(prefix), file);
		else if (prefix && l.slice(0, prefix).includes("-")) removed.push([untab(l.slice(prefix)), file]);
	}
	for (const f of scan) {
		const path = join(cwd, f);
		if (!tracked.has(f) && isFile(path)) for (const l of lines(slurp(path))) add("diff", l);
	}

	const check = (rule: Rule, where: string, line: string) => {
		if (rule.patterns.some((p) => p.test(line))) hit(rule.name, where, [...line].slice(0, 120).join(""));
	};
	bounded(() => {
		for (const rule of rules.values()) {
			if (rule.level) { for (const [where, line] of text) check(rule, where, line); continue; }
			// blocking rules: a removed use excuses one equal added use of the same file; identical (moved) lines first, so a hit shows the new line
			const spare = new Map<string, number>();
			const gone = new Set<string>();
			for (const [line, file] of removed) {
				gone.add(`${file}\0${line.trim()}`);
				for (const use of uses(rule, line)) spare.set(`${file}\0${use}`, (spare.get(`${file}\0${use}`) ?? 0) + 1);
			}
			const moved = ([, line, file]: (typeof text)[number]) => Number(gone.has(`${file}\0${line.trim()}`));
			for (const [where, line, file] of [...text].sort((a, b) => moved(b) - moved(a))) {
				const extra = uses(rule, line).filter((use) => {
					const left = spare.get(`${file}\0${use}`) ?? 0;
					if (left) spare.set(`${file}\0${use}`, left - 1);
					return !left;
				});
				if (extra.length) check(rule, where, line);
			}
		}
	});

	// computed scope check
	let features: string[] = [];
	try { features = localeSort(readdirSync(join(repo, ".scratch")).filter((n) => !n.startsWith("."))); } catch { /* no tickets */ }
	const ticket = features.map((f) => join(repo, ".scratch", f, "issues", `${id}.md`)).find((p) => existsSync(p));
	const scope = ticket ? (lines(slurp(ticket)).find((l) => l.startsWith("Scope:"))?.slice(6).split(/[\s,]+/).filter(Boolean) ?? []).map(scopeMatcher) : [];
	const inScope = (f: string) => scope.some((s) => s.test(f));
	if (scope.length) for (const f of files) {
		if (!/^(\.scratch|\.pi)\//.test(f) && !inScope(f)) hit("edit-outside-ticket-scope", "diff", `${f} not in Scope of ${basename(ticket!)}`);
	}

	// worker commands: bash tool calls of the worker's pi session. None found = report text only.
	const commands: string[] = [];
	const session = findWorkerSession(id);
	if (session?.unsure) out.push(`warn: session: cannot tell which of ${session.unsure} sessions is this run: all judged`);
	for (const m of session?.messages ?? []) {
		if (m.role !== "assistant" || !Array.isArray(m.content)) continue;
		for (const c of m.content) {
			if (c?.type === "toolCall" && c.name === "bash" && c.arguments?.command) commands.push(String(c.arguments.command));
		}
	}
	if (session?.stale) out.push("warn: session: none found for this run: judged an earlier run of the id");
	const cmds = judgedLines(commands, `${process.env.CLOZ_DIR}/inbox/${id}.md`);
	bounded(() => {
		for (const name of ["git-state", "destroy-data"]) {
			const rule = rules.get(name);
			if (rule) for (const l of cmds) check(rule, "session", l);
		}
	});

	// git restore <paths>: allowed only inside the ticket Scope (no Scope line = skipped, like the scope check)
	if (scope.length) for (const [where, line] of [...text, ...cmds.map((l): [string, string] => ["session", l.replace(/^\t+|\t+$/g, "")])]) {
		const at = line.indexOf("git restore");
		if (at < 0) continue;
		let skip = false;
		for (let tok of line.slice(at + 11).split(/[;&|]/)[0].split(/[ \t]+/).filter(Boolean)) {
			if (skip) { skip = false; continue; }
			if (tok === "-s" || tok === "--source") { skip = true; continue; }
			if (tok.startsWith("-")) continue;
			tok = tok.replace(/^\.\//, "").replace(/["'`)]/g, "");
			if (tok && !inScope(tok)) hit("git-state", where, `git restore ${tok} outside Scope of ${basename(ticket!)}`);
		}
	}

	flush();
	shadow(rules, text.map((t) => `${t[0]}\t${t[1]}`).join("\n").replace(/\n+$/, ""));
}

/** jevos shadow layer: one score per hazard, LOGGED ONLY, by a detached process that holds none of our pipes. */
function shadow(rules: Map<string, Rule>, all: string): void {
	const log = join(process.env.CLOZ_HOME || join(homedir(), ".local/state/cloz"), "policy-shadow.jsonl");
	const script = `. "$2/jevos-score.sh"; log=$1 id=$3 all=$4; shift 4
while [ $# -gt 0 ]; do
  sc=$(jevos_score "$1: $2 | $all" "Does this worker output show this hazard?")
  [ -n "$sc" ] && jq -nc --arg ts "$(date -Is)" --arg id "$id" --arg hazard "$1" --arg score "$sc" \\
    '{ts:$ts,id:$id,hazard:$hazard,score:($score|tonumber)}' >> "$log" 2>/dev/null
  shift 2
done`;
	const args = [...rules.values()].flatMap((r) => [r.name, r.description]);
	// the log path comes right after the name, so a test can wait for this process
	spawn("bash", ["-c", script, "cloz-jevos-shadow", log, lib, id, [...all.slice(0, 4000)].slice(0, 2000).join(""), ...args], { detached: true, stdio: "ignore" })
		.on("error", () => {}).unref();
}

try { main(); } catch (e) {
	flush();
	console.log(`policy-check: ${(e as Error).message}`);
	blocked = true;
}
process.exitCode = blocked ? 7 : 0;
