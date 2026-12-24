import { type Component, SelectList } from "@earendil-works/pi-tui";
import type { ExtensionUIContext, Theme } from "@earendil-works/pi-coding-agent";

type Keys = Parameters<Parameters<ExtensionUIContext["custom"]>[0]>[2];

/** A list where "/" starts a substring filter (Esc clears it, Enter picks, Backspace edits). `always` items are never filtered out. */
export function filterList(title: string, all: string[], theme: Theme, kb: Keys, done: (value: string | undefined) => void, { visible = 12, start = "", always = [] as string[] } = {}): Component {
	let q = "", typing = false;
	const mk = () => {
		const items = all.filter((i) => always.includes(i) || i.toLowerCase().includes(q.toLowerCase())).map((v) => ({ value: v, label: v }));
		const l = new SelectList(items, visible, {
			selectedPrefix: (t) => theme.fg("accent", t), selectedText: (t) => theme.fg("accent", t),
			description: (t) => theme.fg("muted", t), scrollInfo: (t) => theme.fg("dim", t), noMatch: (t) => theme.fg("warning", t),
		});
		if (!q) l.setSelectedIndex(Math.max(0, all.indexOf(start)));
		l.onSelect = (it) => done(it.value);
		l.onCancel = () => done(undefined);
		return l;
	};
	let list = mk();
	return {
		render: (w) => [
			theme.fg("accent", theme.bold(title)) + (typing || q ? theme.fg("muted", `  /${q}${typing ? "▏" : ""}`) : ""),
			...list.render(w),
			theme.fg("dim", typing ? "type to filter • enter select • esc clear" : "↑↓ navigate • / search • enter select • esc cancel"),
		],
		handleInput(d) {
			if (typing) {
				if (kb.matches(d, "tui.select.cancel")) { typing = false; q = ""; list = mk(); }
				else if (kb.matches(d, "tui.select.confirm") || kb.matches(d, "tui.select.up") || kb.matches(d, "tui.select.down")) { typing = false; list.handleInput(d); }
				else if (d === "\x7f" || d === "\b") { q = q.slice(0, -1); list = mk(); }
				else if (d.length === 1 && d >= " ") { q += d; list = mk(); }
			} else if (d === "/") typing = true;
			else list.handleInput(d === "j" ? "\x1b[B" : d === "k" ? "\x1b[A" : d);
		},
		invalidate: () => list.invalidate(),
	};
}
