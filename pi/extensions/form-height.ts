// The ask_user_question form takes about half the terminal, so the text printed before it stays readable.
// The form package caps itself at 70% of the rows it sees; here it sees 5/7 of them. Done from outside so it
// survives a reinstall or update of the package.
// The working loader (3 rows) is hidden meanwhile: on a 20-row terminal it pushes that text off screen.
// shortcut: tied to that 70% (and its 12-row floor); revisit if the package changes its row budget.
import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";

const WRAPPED = Symbol.for("cloz:form-height");

const bound = <T extends object>(target: T, override: (key: PropertyKey) => unknown): T =>
	new Proxy(target, {
		get(t, key) {
			const own = override(key);
			if (own !== undefined) return own;
			const value = Reflect.get(t, key);
			return typeof value === "function" ? value.bind(t) : value;
		},
	});

export default function formHeight(pi: ExtensionAPI) {
	pi.on("tool_call", (event, ctx) => {
		const ui = ctx.ui as any;
		if (event.toolName !== "ask_user_question" || !ui?.custom || ui.custom[WRAPPED]) return undefined;
		const custom = ui.custom;
		ui.custom = Object.assign((factory: any, options?: any) => {
			if (options?.blocked?.kind !== "question" || options.overlay) return custom(factory, options);
			ui.setWorkingVisible?.(false);
			const answer = custom((tui: any, ...rest: unknown[]) => {
				const terminal = bound(tui.terminal, (key) => (key === "rows" ? Math.ceil((tui.terminal.rows * 5) / 7) : undefined));
				return factory(bound(tui, (key) => (key === "terminal" ? terminal : undefined)), ...rest);
			}, options);
			return Promise.resolve(answer).finally(() => ui.setWorkingVisible?.(true));
		}, { [WRAPPED]: true });
		return undefined;
	});
}
