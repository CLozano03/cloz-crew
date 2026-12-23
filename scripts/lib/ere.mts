// A `grep -Ei` pattern as a JavaScript RegExp. Only syntax that means the same in both is accepted; anything else throws,
// because a pattern that silently matches something different would report clean by mistake.
const SPECIAL = "^$\\.*+?()[]{}|/";
const lit = (c: string): string => (SPECIAL.includes(c) ? `\\${c}` : c);
const inClass = (c: string): string => ("\\]^-[".includes(c) ? `\\${c}` : c);

function bracket(p: string, at: number): [string, number] {
	let i = at + 1, out = "[";
	if (p[i] === "^") { out += "^"; i++; }
	for (let first = true; ; first = false) {
		const c = p[i];
		if (c === undefined) throw new Error("unclosed [");
		if (c === "]" && !first) return [`${out}]`, i + 1];
		if (c === "\\") throw new Error("backslash inside [ ] is literal in grep, an escape in JavaScript");
		if (c === "[" && ":.=".includes(p[i + 1] ?? "")) throw new Error("[[:class:]] is not supported");
		const end = p[i + 2];
		if (p[i + 1] === "-" && end !== undefined && end !== "]") {
			if (!/^[ -~]{2}$/.test(c + end) || end === "\\" || end === "[") throw new Error(`range ${c}-${end} is not supported`);
			out += `${inClass(c)}-${inClass(end)}`;
			i += 3;
		} else { out += inClass(c); i++; }
	}
}

export function ere(p: string): RegExp {
	let out = "", i = 0;
	let atom = false; // something a quantifier can apply to
	while (i < p.length) {
		const c = p[i];
		if (c === "\r") throw new Error("carriage return (CRLF rule file?)");
		const quantifier = c === "{" ? /^\{\d+(,\d*)?\}/.exec(p.slice(i))?.[0] : "*+?".includes(c) ? c : undefined;
		if (quantifier) {
			if (!atom) throw new Error(`nothing to repeat before ${quantifier} (lazy and (?...) forms are not grep -E)`);
			out += quantifier; i += quantifier.length; atom = false;
		} else if (c === "{" || c === "}") {
			throw new Error(`${c} is not a {n}, {n,} or {n,m} repetition; write \\${c}`);
		} else if (c === "[") {
			const [cls, next] = bracket(p, i);
			out += cls; i = next; atom = true;
		} else if (c === "\\") {
			const e = p[i + 1];
			// letters, digits and \< \> \` \' are classes, anchors or back-references in one of the two
			if (e === undefined || !/^[!-~]$/.test(e) || /[A-Za-z0-9<>`']/.test(e)) throw new Error(`\\${e ?? ""} differs between grep and JavaScript`);
			out += lit(e); i += 2; atom = true;
		} else {
			if (c === ".") out += "[^\\n]";
			else if ("^$()|".includes(c)) out += c;
			else out += lit(c);
			atom = !"^$(|".includes(c);
			i++;
		}
	}
	return new RegExp(out, "iu"); // throws on what is still not valid: unmatched ( ), {2,1}
}
