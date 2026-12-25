// Alt+G: read-only viewer of the changes in every worktree of the repository.
import { spawnSync } from "node:child_process";
import { existsSync } from "node:fs";
import { join } from "node:path";
import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";
import { ChangesPanel } from "../lib/changes-panel.ts";
import { loadChanges, loadDiff } from "../lib/changes.ts";

/** Hands the terminal to $VISUAL / $EDITOR; no shell, so file names are never syntax. */
export function openInEditor(tui: { stop(): void; start(): void; requestRender(force?: boolean): void }, root: string, path: string): string | undefined {
	const [cmd, ...args] = (process.env.VISUAL || process.env.EDITOR || "").split(" ").filter(Boolean);
	if (!cmd) return "Set $VISUAL or $EDITOR.";
	if (!existsSync(join(root, path))) return "The file no longer exists.";
	tui.stop();
	try {
		const r = spawnSync(cmd, [...args, join(root, path)], { cwd: root, stdio: "inherit" });
		return r.error || r.status !== 0 ? "The editor failed." : undefined;
	} finally {
		tui.start();
		tui.requestRender(true);
	}
}

export default function changes(pi: ExtensionAPI): void {
	pi.registerShortcut("alt+g", {
		description: "Show changes of every worktree",
		handler: async (ctx) => {
			if (!ctx.hasUI) return;
			await ctx.ui.custom<void>((tui, theme, _kb, done) => {
				const panel = new ChangesPanel({
					fg: (role, text) => theme.fg(role, text),
					rows: () => tui.terminal.rows,
					load: loadDiff,
					open: (tree, file) => openInEditor(tui, tree.root, file.path),
					close: () => done(),
					requestRender: () => tui.requestRender(),
				});
				void loadChanges(ctx.cwd).then((trees) => panel.set(trees));
				return panel;
			}, { overlay: true, overlayOptions: { anchor: "top-left", width: "100%", maxHeight: "100%", margin: 0 } });
		},
	});
}
