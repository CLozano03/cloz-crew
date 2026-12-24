/**
 * Band behind sent prompts (lib/band.ts). One wrapper around pi's UserMessageComponent.render, installed at
 * session_start so it stays outside pi-claude-code-ui's own patch (which skips its band without terminal colours).
 */
import { type ExtensionAPI, UserMessageComponent } from "@earendil-works/pi-coding-agent";
import { promptBand } from "../lib/band.ts";

const WRAPPED = Symbol.for("cloz:prompt-band");
const THEME = Symbol.for("cloz:prompt-band-theme");

export default function promptBandExtension(pi: ExtensionAPI) {
	pi.on("session_start", (_event, ctx) => {
		const proto = UserMessageComponent.prototype as any;
		// the wrapper outlives the session and a stale ctx throws: keep `ui`, whose theme getter follows theme changes
		const { ui } = ctx;
		proto[THEME] = () => ui.theme;
		if (proto[WRAPPED]) return;
		const render = proto.render;
		proto.render = function (width: number) {
			return render.call(this, width).map((line: string) => promptBand(line, width, proto[THEME]()));
		};
		proto[WRAPPED] = true;
	});
}
