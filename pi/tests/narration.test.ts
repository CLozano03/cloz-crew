import { test } from "node:test";
import assert from "node:assert/strict";
import { AssistantMessageComponent, initTheme } from "@earendil-works/pi-coding-agent";
import narration from "../extensions/narration.ts";

initTheme("dark");

// First 48 bytes of two signatures from a real claude-opus-5-6 session: the protobuf header that carries the label.
const NARRATION = "CAQS4xQKEQgkGAI4AUIJbmFycmF0aW9uEgxzEi/5nnGdq7X4G/0aDPHLgyFFQl5I";
const REASONING = "CAQSmQUKEAgkGAI4AUIIdGhpbmtpbmcSDIwa+yw8Rcj6xN40ehoM+wXa4EHAut+0";

const block = (thinking: string, thinkingSignature?: string) => ({ type: "thinking", thinking, thinkingSignature });
const message = (...content: unknown[]) => ({ role: "assistant", api: "anthropic-messages", stopReason: "toolUse", content: [...content, { type: "toolCall", id: "1", name: "ask_user_question", arguments: {} }] }) as any;

const handlers: Record<string, any> = {};
narration({ on: (event: string, h: unknown) => { handlers[event] = h; } } as any);
handlers.session_start({}, {});

const show = (m: any) => new AssistantMessageComponent(m, true, undefined, "").render(80).join("\n");

test("narration is shown, reasoning stays hidden, and the message sent back is unchanged", () => {
	const m = message(block("SECRET reasoning", REASONING), block("Here is the plan.", NARRATION));
	const sent = structuredClone(m);
	const out = show(m);
	assert.match(out, /Here is the plan\./);
	assert.doesNotMatch(out, /SECRET/);
	assert.deepEqual(m, sent);
});

test("narration still shows when streamed into an existing component and re-rendered", () => {
	const m = message(block("", NARRATION));
	const c = new AssistantMessageComponent(undefined, true, undefined, "");
	c.updateContent(m, true);
	m.content[0].thinking = "Streamed summary.";
	c.updateContent(m, true);
	c.invalidate();
	assert.match(c.render(80).join("\n"), /Streamed summary\./);
});

test("a missing, malformed or changed label stays hidden", () => {
	const renamed = Buffer.from(NARRATION, "base64").toString("latin1").replace("narration", "narratio2");
	for (const signature of [undefined, "", "%%% not base64 %%%", '{"id":"rs_1"}', Buffer.from(renamed, "latin1").toString("base64"), Buffer.from(`${"x".repeat(200)}B\x09narration`).toString("base64")]) {
		assert.doesNotMatch(show(message(block("SECRET reasoning", signature))), /SECRET/, String(signature));
	}
});

test("an unrecognised label warns once, so lost narration is noticed", () => {
	const warnings: string[] = [];
	const ctx = { ui: { notify: (text: string) => warnings.push(text) } };
	const end = (m: any) => handlers.message_end({ message: m }, ctx);
	end(message(block("a", REASONING), block("b", NARRATION), block("", "junk")));
	end({ ...message(block("cut off", "")), stopReason: "aborted" });
	end(message({ ...block("[Reasoning redacted]", "opaque"), redacted: true }));
	end({ ...message(block("other provider", "junk")), api: "openai-responses" });
	end({ ...message(block("e", "EpgECrgBCBQYAipA")), model: "claude-haiku-4-5" }); // its signatures never carry a label
	assert.equal(warnings.length, 0);
	end(message(block("c", "junk")));
	end(message(block("d")));
	assert.equal(warnings.length, 1);
	assert.match(warnings[0]!, /narration/);
});
