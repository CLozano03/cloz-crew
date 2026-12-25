// The API returns what the model writes before a tool call as a `thinking` block (a summary; it cannot come whole),
// which hideThinkingBlock hides. Show those as text: a render-time copy, the stored block and its signature stay as is.
// Only the signature tells them apart, by an undocumented label: anything else stays hidden, and an unknown one warns
// (except on claude-haiku-4, whose signatures carry no label).
// shortcut: if the API ever labels narration "thinking", nothing warns; then ask for thinking.display "updates" (beta).
import { AssistantMessageComponent, type ExtensionAPI } from "@earendil-works/pi-coding-agent";

const WRAPPED = Symbol.for("cloz:narration");

/** The label in the signature's protobuf header: field 8, length-prefixed. */
function label(block: any): "narration" | "thinking" | undefined {
	if (typeof block.thinkingSignature !== "string") return undefined;
	const head = Buffer.from(block.thinkingSignature.slice(0, 88), "base64").toString("latin1");
	return head.includes("B\x09narration") ? "narration" : head.includes("B\x08thinking") ? "thinking" : undefined;
}

const shown = (message: any) => {
	if (!Array.isArray(message?.content)) return message;
	let changed = false;
	const content = message.content.map((b: any) => {
		if (b?.type !== "thinking" || !b.thinking || label(b) !== "narration") return b;
		changed = true;
		return { type: "text", text: b.thinking };
	});
	return changed ? { ...message, content } : message;
};

export default function narration(pi: ExtensionAPI) {
	let warned = false;
	// At session_start, so it wraps outside pi-claude-code-ui's own patch and that one sees plain text too.
	pi.on("session_start", () => {
		const proto = AssistantMessageComponent.prototype as any;
		if (proto[WRAPPED]) return;
		const update = proto.updateContent;
		proto.updateContent = function (message: any, ...rest: unknown[]) {
			return update.call(this, shown(message), ...rest);
		};
		proto[WRAPPED] = true;
	});
	pi.on("message_end", (event, ctx) => {
		const m = event.message as any;
		if (warned || m.api !== "anthropic-messages" || m.model?.startsWith("claude-haiku-4") || m.stopReason === "error" || m.stopReason === "aborted") return;
		if (!m.content.some((b: any) => b.type === "thinking" && b.thinking && !b.redacted && !label(b))) return;
		warned = true;
		ctx.ui.notify("cloz: unknown thinking label from the API; narration before tool calls may be hidden (pi/extensions/narration.ts)", "warning");
	});
}
