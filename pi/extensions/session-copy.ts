// Own copy of a second session (scripts/session.sh decides everything): commit after each answer, say what is pending on open.
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import type { ExtensionAPI, ExtensionContext } from "@earendil-works/pi-coding-agent";

const SCRIPT = join(dirname(fileURLToPath(import.meta.url)), "..", "..", "scripts", "session.sh");

export default function sessionCopy(pi: ExtensionAPI): void {
	if (process.env.CLOZ_WORKER === "1") return;
	const run = async (ctx: ExtensionContext, cmd: "commit" | "list") => {
		const r = await pi.exec("bash", [SCRIPT, cmd], { cwd: ctx.cwd, timeout: 60_000 });
		if (r.code !== 0) ctx.ui.notify(r.stderr.trim() || `cloz-session ${cmd} did not finish`, "warning");
		else if (r.stdout.trim()) ctx.ui.notify(r.stdout.trim(), "warning");
	};
	pi.on("session_start", async (event, ctx) => {
		if (event.reason === "startup") await run(ctx, "list");
	});
	pi.on("agent_settled", async (_event, ctx) => run(ctx, "commit"));
}
