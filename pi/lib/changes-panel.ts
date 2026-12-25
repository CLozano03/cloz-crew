// Two-pane overlay of the changes viewer: files by worktree on the left, the selected diff on the right.
import { Key, matchesKey, truncateToWidth } from "@earendil-works/pi-tui";
import { basename, dirname } from "node:path";
import type { Diff, FileChange, Worktree } from "./changes.ts";
import { fit, frame } from "./frame.ts";

export interface PanelDeps {
	fg(role: "border" | "accent" | "dim" | "muted" | "text" | "warning" | "toolDiffAdded" | "toolDiffRemoved" | "toolDiffContext", text: string): string;
	rows(): number;
	load(tree: Worktree, file: FileChange): Promise<Diff>;
	/** Returns why the file could not be opened. */
	open(tree: Worktree, file: FileChange): string | undefined;
	close(): void;
	requestRender(): void;
}

/** Nothing from the repository reaches the terminal with control or bidi-override characters. */
const clean = (s: string) => s.replace(/\t/g, "  ").replace(/\r$/, "").replace(/[\x00-\x1f\x7f-\x9f\u202a-\u202e\u2066-\u2069]/g, "·");

type Entry = { tree: Worktree; file: FileChange };

export class ChangesPanel {
	private trees: Worktree[] = [];
	private message: string | undefined = "Loading changes…";
	private entries: Entry[] = [];
	private selected = 0;
	private top = 0;
	private scroll = 0;
	private notice = "";
	private diffs = new Map<FileChange, string[]>();
	private deps: PanelDeps;

	constructor(deps: PanelDeps) { this.deps = deps; }

	set(trees: Worktree[] | undefined): void {
		this.trees = trees ?? [];
		this.message = !trees ? "Not a git repository." : trees.length ? undefined : "No changes in any worktree.";
		this.entries = this.trees.flatMap((tree) => tree.files.map((file) => ({ tree, file })));
		this.select(0);
	}

	handleInput(data: string): void {
		if (matchesKey(data, Key.escape) || data === "q") return this.deps.close();
		// ctrl+j is a bare line feed: check the scroll keys first.
		if (matchesKey(data, Key.ctrl("j"))) this.scroll += this.page();
		else if (matchesKey(data, Key.ctrl("k"))) this.scroll = Math.max(0, this.scroll - this.page());
		else if (data === "j" || matchesKey(data, Key.down)) return this.select(this.selected + 1);
		else if (data === "k" || matchesKey(data, Key.up)) return this.select(this.selected - 1);
		else if (data === "o") {
			const entry = this.entries[this.selected];
			if (entry) this.notice = this.deps.open(entry.tree, entry.file) ?? "";
		}
		this.deps.requestRender();
	}

	private body(): number { return Math.max(1, this.deps.rows() - 4); }
	private page(): number { return Math.max(1, this.body() - 1); }

	private select(index: number): void {
		const next = Math.max(0, Math.min(this.entries.length - 1, index));
		if (next !== this.selected) { this.selected = next; this.scroll = 0; this.notice = ""; }
		const entry = this.entries[this.selected];
		if (entry && !this.diffs.has(entry.file)) {
			this.diffs.set(entry.file, [this.deps.fg("dim", "Loading…")]);
			void this.deps.load(entry.tree, entry.file).then((d) => {
				this.diffs.set(entry.file, d.text === undefined ? [this.deps.fg("dim", d.note ?? "")] : d.text.split("\n").map((raw) => {
					const role = raw.startsWith("+") ? "toolDiffAdded" : raw.startsWith("-") ? "toolDiffRemoved" : raw.startsWith("@@") ? "accent" : "toolDiffContext";
					return this.deps.fg(role, clean(raw));
				}));
				this.deps.requestRender();
			});
		}
		this.deps.requestRender();
	}

	/** Left column: a header per worktree, then its files; `at` is the selected row. */
	private list(): { rows: string[]; at: number } {
		const { fg } = this.deps;
		const rows: string[] = [];
		let at = 0, i = 0;
		for (const tree of this.trees) {
			rows.push(fg("accent", clean(`${basename(tree.root)} (${tree.branch})`)));
			if (tree.note) rows.push(fg("warning", `  ⚠ ${tree.note}`));
			for (const file of tree.files) {
				const selected = i++ === this.selected;
				if (selected) at = rows.length;
				const dir = dirname(file.path);
				rows.push(`${selected ? fg("accent", "▸") : " "} ${fg(selected ? "text" : "muted", `${file.status} ${clean(basename(file.path))}`)}${dir === "." ? "" : `  ${fg("dim", clean(dir))}`}`);
			}
		}
		return { rows, at };
	}

	render(width: number): string[] {
		const { fg } = this.deps;
		const height = this.body();
		const inner = Math.max(0, width - 4);
		const left = this.message ? 0 : Math.min(48, Math.max(12, Math.floor(inner * 0.35)));
		const right = Math.max(0, inner - left - 3);

		const { rows, at } = this.list();
		if (at < this.top) this.top = at;
		else if (at >= this.top + height) this.top = at - height + 1;
		this.top = Math.max(0, Math.min(this.top, rows.length - height));
		if (at === 1) this.top = 0; // keep the first header visible

		const entry = this.entries[this.selected];
		const head = entry ? fg("accent", clean(`${entry.file.status} ${entry.file.from ? `${entry.file.from} → ` : ""}${entry.file.path}`)) : "";
		const diff = entry ? this.diffs.get(entry.file)! : [];
		this.scroll = Math.max(0, Math.min(this.scroll, diff.length - (height - 1)));
		const pane = [head, ...diff.slice(this.scroll, this.scroll + height - 1)];

		const body = Array.from({ length: height }, (_, y) => this.message
			? (y ? "" : fg("muted", this.message))
			: `${fit(rows[this.top + y] ?? "", left)} ${fg("border", "│")} ${truncateToWidth(pane[y] ?? "", right, "…")}`);
		const hints = ([["j/k", "file"], ["ctrl+j/k", "scroll"], ["o", "open in editor"], ["esc", "close"]] as const)
			.map(([k, label]) => `${fg("accent", k)} ${fg("dim", label)}`).join(fg("dim", " · "));
		const footer = this.notice ? `${fg("warning", this.notice)}  ${hints}` : hints;
		return frame("Changes", [body, [footer]], width, (s) => fg("border", s));
	}

	invalidate(): void {}
}
