/** Cap a tool's text output: keep the head and the tail (test results and errors are usually at the end), drop the middle. */
export interface Cap {
	text: string;
	cut: boolean;
	lines: number;
	bytes: number;
}

export function truncateOutput(text: string, maxLines: number, maxBytes: number, note: (lines: number, bytes: number) => string): Cap {
	const lines = text.split("\n");
	const bytes = Buffer.byteLength(text);
	if (lines.length <= maxLines && bytes <= maxBytes) return { text, cut: false, lines: lines.length, bytes };
	const head = Math.ceil(maxLines / 3);
	const tail = maxLines - head;
	let kept = lines.length > maxLines ? [...lines.slice(0, head), "", note(lines.length, bytes), "", ...lines.slice(-tail)].join("\n") : text;
	// shortcut: a few very long lines are cut by characters, not by line; upgrade if that hides useful data.
	if (Buffer.byteLength(kept) > maxBytes) {
		const half = Math.floor(maxBytes / 2);
		kept = `${kept.slice(0, half)}\n\n${note(lines.length, bytes)}\n\n${kept.slice(-half)}`;
	}
	return { text: kept, cut: true, lines: lines.length, bytes };
}
