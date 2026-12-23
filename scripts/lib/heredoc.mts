// Which lines of a worker's shell commands count as run. Only the body of a heredoc that goes straight to the
// worker's own report is left out; anything else, or unclear, stays judged.

interface Heredoc { body: string[]; opener: string }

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
const READS = /^\s*(cat|ls|wc|head|tail|grep|diff|stat|test|\[)(\s|$)/;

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

/** One command: the lines always judged, and the bodies that only go to the report. */
function split(command: string, report: string): { judged: string[]; data: Heredoc[] } {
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
			// unquoted, the shell runs substitutions (a trailing backslash can split one)
			if (opens.length !== 1 || file !== report || (!quoted && body.some((l) => /\$\(|`|\\$/.test(l)))) judged.push(...body);
			else data.push({ body, opener: piece });
		}
	}
	return { judged, data };
}

/** True when some command names the report in a way that is not plainly reading it. */
function used(lines: string[], report: string, openers: string[]): boolean {
	let text = lines.join("\n");
	for (const o of openers) text = text.replace(o.trim(), "");
	const name = report.split("/").at(-1)!.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
	const named = new RegExp(`(^|[^\\w.-])${name}($|[^\\w.-]|\\.(\\s|$))`);
	return text.split(/\n|;|&&|\|\||(?<![>&])&(?![>&\d])/).some((list) => named.test(list)
		&& (/\$\(|`|<\(|>/.test(list.replace(/2>\s*(&1|\/dev\/null)/g, "")) || !list.split("|").every((stage) => READS.test(stage))));
}

export function judgedLines(commands: string[], report: string): string[] {
	const parts = commands.map((c) => split(c, report));
	const judged = parts.flatMap((p) => p.judged);
	const data = parts.flatMap((p) => p.data);
	if (used(judged, report, data.map((d) => d.opener))) judged.push(...data.flatMap((d) => d.body));
	return judged;
}
