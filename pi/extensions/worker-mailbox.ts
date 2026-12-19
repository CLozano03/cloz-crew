/**
 * Worker side of cloz-send (see docs/STEERING.md). Active only when CLOZ_WORKER=1.
 * Polls $CLOZ_DIR/steer/<worker-id>/ for `<epoch-ms>-<steer|now|after>.md`, delivers in timestamp order,
 * moves the file to done/ and writes `<name>.ack`. `.alive` is touched every few seconds so senders know the mailbox is live.
 */
import { appendFileSync, existsSync, mkdirSync, readdirSync, readFileSync, renameSync, rmSync, utimesSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";

const POLL_MS = 1500;
const ALIVE_MS = 4000;

// read line in $CLOZ_DIR/messages.jsonl; a "[from X] decision <id> answered" message is a decision, anything else a send
function logRead(base: string, to: string, text: string): void {
	const m = /^\[from ([^\]]+)\] (.*)/s.exec(text);
	const d = /^decision (\S+) answered/.exec(m?.[2] ?? "");
	const line = { ts: new Date().toISOString(), from: m?.[1] ?? "unknown", to, kind: d ? "decision" : "send", reason: (m?.[2] ?? text).split("\n")[0].slice(0, 200), ref: d?.[1] ?? "", status: "read" };
	try { appendFileSync(join(base, "messages.jsonl"), `${JSON.stringify(line)}\n`); } catch {}
}

export default function workerMailbox(pi: ExtensionAPI): void {
	if (process.env.CLOZ_WORKER !== "1") return;
	let poll: ReturnType<typeof setInterval> | undefined;
	let alive: ReturnType<typeof setInterval> | undefined;
	let dir = "";

	pi.on("session_start", async (_e, ctx) => {
		if (poll) return;
		const id = process.env.CLOZ_WORKER_ID || process.env.HERDR_AGENT_NAME;
		let base = process.env.CLOZ_DIR;
		if (!base) {
			const scripts = join(process.env.CLOZ_ROOT ?? "", "scripts");
			const p = await pi.exec("bash", ["-c", `cd "$1" && . "$2/lib.sh" >/dev/null 2>&1 && printf %s "$CLOZ_DIR"`, "_", ctx.cwd, scripts]);
			base = p.code === 0 ? p.stdout.trim() : "";
		}
		if (!id || !base) return;
		dir = join(base, "steer", id);
		mkdirSync(join(dir, "done"), { recursive: true });
		const touch = () => {
			try {
				const f = join(dir, ".alive");
				if (existsSync(f)) utimesSync(f, new Date(), new Date());
				else writeFileSync(f, String(process.pid));
			} catch {}
		};
		touch();
		alive = setInterval(touch, ALIVE_MS);
		alive.unref?.();
		let busy = false;
		poll = setInterval(async () => {
			if (busy) return;
			busy = true;
			try {
				const files = readdirSync(dir).filter((f) => /^\d+-(steer|now|after)\.md$/.test(f)).sort();
				for (const f of files) {
					const mode = /-(steer|now|after)\.md$/.exec(f)![1];
					let text = readFileSync(join(dir, f), "utf8").trim();
					renameSync(join(dir, f), join(dir, "done", f));
					writeFileSync(join(dir, "done", f.replace(/\.md$/, ".ack")), `${Date.now()}\n`);
					if (!text) continue;
					logRead(base, id, text);
					if (mode === "now") {
						ctx.abort();
						for (let i = 0; i < 30 && !ctx.isIdle(); i++) await new Promise((r) => setTimeout(r, 100));
						text = `[interrupted by orchestrator] ${text}`;
						if (ctx.isIdle()) pi.sendUserMessage(text);
						else pi.sendUserMessage(text, { deliverAs: "steer" });
					} else pi.sendUserMessage(text, { deliverAs: mode === "after" ? "followUp" : "steer" });
				}
			} catch {}
			busy = false;
		}, POLL_MS);
		poll.unref?.();
	});

	pi.on("session_shutdown", async () => {
		if (poll) clearInterval(poll);
		if (alive) clearInterval(alive);
		poll = alive = undefined;
		if (dir) rmSync(join(dir, ".alive"), { force: true });
	});
}
