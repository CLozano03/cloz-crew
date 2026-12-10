// Commands whose exit code 1 is an answer, not a failure: diff/cmp (files differ), grep/rg (no match),
// test/[ (false), pgrep (no process), git check-ignore / diff --quiet / diff --exit-code. Anything else, or any
// other exit code (2 = real error for all of them), stays an error.
const ONE_IS_ANSWER = new Set(["diff", "cmp", "grep", "egrep", "fgrep", "rg", "test", "[", "pgrep"]);
const GIT_ONE_IS_ANSWER = new Set(["check-ignore", "diff", "merge-base"]);

/** Exit code from the text pi appends to a failed bash result, or undefined. */
export function exitCodeOf(text: string): number | undefined {
	const m = /Command exited with code (\d+)\s*$/.exec(text);
	return m ? Number(m[1]) : undefined;
}

/** Last simple command of a shell line (what decides `$?`), without leading env assignments / sudo. */
function lastCommand(line: string): string[] {
	const segments = line.split(/&&|\|\||;|\||\n/).map((s) => s.trim()).filter(Boolean);
	const words = (segments.at(-1) ?? "").split(/\s+/);
	while (words.length && (/^\w+=/.test(words[0]) || words[0] === "sudo" || words[0] === "command")) words.shift();
	return words;
}

export function isBenignExit(command: string, exitCode: number | undefined): boolean {
	if (exitCode !== 1) return false;
	const [cmd, sub] = lastCommand(command);
	if (!cmd) return false;
	if (ONE_IS_ANSWER.has(cmd)) return true;
	return cmd === "git" && GIT_ONE_IS_ANSWER.has(sub ?? "");
}
