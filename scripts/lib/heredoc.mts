// Which lines of a worker's shell commands count as run. Only the body of a heredoc that goes straight to a file
// that is never run is left out; anything unclear stays judged.

interface Heredoc { body: string[]; target: string; opener: string }

const WORD = String.raw`(?:"[\w./~{}$-]+"|'[\w./~-]+'|[\w./~{}$-]+)`;
const OPEN = String.raw`<<-?[ \t]*(?:'\w+'|"\w+"|\\?\w+)`;
const CAT = new RegExp(String.raw`^\s*cat(?:\s+(?:${OPEN}|>>?\s*${WORD}|2>\s*/dev/null))+\s*$`);
const TEE = new RegExp(String.raw`^\s*tee(?:\s+-a)?\s+(?<file>${WORD})(?=.*>\s*/dev/null)(?:\s+(?:${OPEN}|>\s*/dev/null))+\s*$`);
/** The one file a `cat`/`tee` piece writes, or undefined when it is not plainly that. */
function writes(piece: string): string | undefined {
	const tee = TEE.exec(piece);
	if (tee) return tee.groups!.file;
	if (!CAT.test(piece)) return;
	// a repeated group forgets its captures, so the targets are found apart
	const files = [...piece.replace(/2>\s*\/dev\/null/g, "").matchAll(new RegExp(`>>?\\s*(${WORD})`, "g"))];
	return files.length === 1 ? files[0][1] : undefined;
}
// run without being named: build files, shell start-up files, hooks
const SELF_RUN = /^(GNUmakefile|[Mm]akefile|justfile|package\.json|crontab|\.\w*rc|\.(bash_)?profile)$|(^|\/)(hooks|bin|cron[^/]*)\//;
const SAFE = /^\s*(cat|ls|wc|head|tail|grep|rg|diff|stat|rm|test|\[|mkdir|echo|printf|cloz-progress|sed -n|git (add|diff|status|log|show|commit))(\s|$)/;
// an interpreter given a glob or a bare variable may run any file
const RUNS_ANY = /(^|[\s;&|(])(bash|sh|zsh|source|\.|python3?|node|perl|ruby)\s+(-\S+\s+)*("?\$\{?\w+\}?"?(\s|;|$)|[^\s;&|]*\*)/m;

/** The quote state after `line`, and the line without its comment. */
function lex(line: string, quote: string): { quote: string; code: string } {
	for (let i = 0; i < line.length; i++) {
		const c = line[i];
		if (c === "\\" && quote !== "'") i++;
		else if (quote) { if (c === quote.at(-1)) quote = ""; }
		else if (c === "$" && line[i + 1] === "'") { quote = "$'"; i++; }
		else if (c === "'" || c === '"') quote = c;
		else if (c === "#" && /(^|[\s;&|(])$/.test(line.slice(0, i))) return { quote, code: line.slice(0, i) };
	}
	return { quote, code: line };
}

/** Lines of an unquoted body that the shell runs: from a substitution that does not plainly close on its line, all of them. */
function substituted(body: string[]): string[] {
	if (body.some((l) => l.endsWith("\\"))) return body;
	const out: string[] = [];
	for (const [i, l] of body.entries()) {
		if (!/\$\(|`/.test(l)) continue;
		if (/\$\(|`/.test(l.replace(/\$\([^()'"`]*\)|`[^`]*`/g, ""))) return [...out, ...body.slice(i)];
		out.push(l);
	}
	return out;
}

/** One command: the lines always judged, and the bodies that are only data unless their file is run. */
function split(command: string): { judged: string[]; data: Heredoc[] } {
	const lines = command.split("\n");
	const judged: string[] = [], data: Heredoc[] = [];
	let quote = "", logical = "";
	for (let i = 0; i < lines.length; ) {
		const line = lines[i++];
		judged.push(line);
		const lexed = lex(line, quote);
		const inside = quote !== "";
		quote = lexed.quote;
		logical += lexed.code;
		if (/(\\|\||&&)\s*$/.test(lexed.code) && !/<</.test(lexed.code)) { logical = logical.replace(/\\\s*$/, " "); continue; }
		const whole = logical;
		logical = "";
		// openers outside quotes only: blank the quoted text, keeping quoted delimiters
		const bare = whole.replace(/(<<-?[ \t]*(?:'\w+'|"\w+"))|'[^']*'|"(?:\\.|[^"\\])*"/g, (m, open) => open ?? '""');
		if (inside || quote) continue;
		const opens = [...bare.matchAll(/(?<!<)<<(?!<)(-?)[ \t]*(['"\\]?)([A-Za-z_]\w*)?/g)];
		for (const [, dash, quoted, delim] of opens) {
			let end = i;
			while (delim && end < lines.length && (dash ? lines[end].replace(/^\t+/, "") : lines[end]) !== delim) end++;
			if (!delim || end === lines.length) { judged.push(...lines.slice(i)); return { judged, data }; }
			const body = lines.slice(i, end);
			i = end + 1;
			const piece = whole.split(/;|&&|\|\|/).find((p) => p.includes("<<")) ?? "";
			const file = writes(piece)?.replace(/["']/g, "");
			const name = file?.split("/").at(-1);
			if (opens.length !== 1 || !file || !name || name.includes("$") || (/^\/(dev|proc)\//.test(file) && file !== "/dev/null")) { judged.push(...body); continue; }
			if (SELF_RUN.test(name) || SELF_RUN.test(file)) { judged.push(...body); continue; }
			if (!quoted) judged.push(...substituted(body));
			data.push({ body, target: name, opener: piece });
		}
	}
	return { judged, data };
}

/** True when some command names the file in a way that is not plainly reading it. */
function runs(lines: string[], name: string, openers: string[]): boolean {
	let text = lines.join("\n");
	for (const o of openers) text = text.replace(o.trim(), "");
	if (RUNS_ANY.test(text)) return true;
	const named = new RegExp(`(^|[^\\w.-])${name.replace(/[.*+?^${}()|[\]\\]/g, "\\$&")}($|[^\\w.-]|\\.(\\s|$))`);
	return text.split(/\n|;|&&|\|\||(?<![>&])&(?![>&\d])/).some((list) => named.test(list)
		&& (/\$\(|`|<\(|>/.test(list.replace(/2>\s*(&1|\/dev\/null)/g, "")) || !list.split("|").every((stage) => SAFE.test(stage))));
}

export function judgedLines(commands: string[]): string[] {
	const parts = commands.map(split);
	const judged = parts.flatMap((p) => p.judged);
	let data = parts.flatMap((p) => p.data);
	const openers = data.map((d) => d.opener);
	// a body that runs may itself run another file: repeat until nothing changes
	for (let found = true; found; ) {
		found = false;
		data = data.filter((d) => {
			if (!runs(judged, d.target, openers)) return true;
			judged.push(...d.body);
			found = true;
			return false;
		});
	}
	return judged;
}
