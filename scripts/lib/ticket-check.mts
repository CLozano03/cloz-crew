// cloz-ticket-check (usage in ../ticket-check.sh). The default feature still comes from lib.sh (current_issues_dir).
import { spawnSync } from "node:child_process";
import { readdirSync, realpathSync, statSync } from "node:fs";
import { dirname, join } from "node:path";
import { localeSort, read } from "./state.mts";

/** The issues dir of a feature ("" = the default one), or null when lib.sh says there is none (it prints why). */
function issuesDir(name: string): string | null {
	// The name is positional, never pasted into the program text.
	const r = spawnSync("bash", ["-c", 'set -uo pipefail; . "$1" && current_issues_dir "$2"', "cloz-ticket-check", join(import.meta.dirname, "..", "lib.sh"), name],
		{ encoding: "utf8", stdio: ["ignore", "pipe", "inherit"] });
	return r.status === 0 ? r.stdout : null;
}

const stat = (path: string) => { try { return statSync(path); } catch { return undefined; } };

function check(file: string): boolean {
	const fail = (why: string) => { console.log(`${file}: ${why}`); return false; };
	if (!stat(file)?.isFile()) return fail("not a file");
	const abs = realpathSync(file);
	if (!/\/\.scratch\/[^]*\/issues\/[0-9][0-9][^]*\.md$/.test(abs)) return fail("not under .scratch/<feature>/issues/NN-*.md; create it with /to-tickets");
	const feature = dirname(dirname(abs));
	const text = read(file);
	const approved = read(join(feature, ".approved")).split("\n");
	let ok = true;
	if (!stat(join(feature, "spec.md"))?.isFile()) ok = fail("no spec.md next to issues/ (write the spec first)");
	if (!(approved.includes("spec") && approved.includes("tickets"))) ok = fail("spec/tickets not approved (cloz-phase approve spec|tickets, after the human approves)");
	if (!/blocked by/i.test(text)) ok = fail("no 'Blocked by' line (declare edges, or 'None (can start immediately)')");
	if (!/(^|\n)[\t\v\f\r ]*- \[[ xX]\]/.test(text)) ok = fail("no acceptance criteria checkbox ('- [ ] ...')");
	return ok;
}

/** The NN-*.md of a directory, as the shell glob lists them. */
function tickets(dir: string): string[] {
	let names: string[] = [];
	try { names = readdirSync(dir); } catch { /* unreadable: no tickets */ }
	return localeSort(names.filter((n) => /^[0-9][^]*\.md$/.test(n))).map((n) => `${dir}/${n}`);
}

function main(args: string[]): number {
	if (!args.length) {
		const dir = issuesDir("");
		if (dir === null) return 2;
		args = [dir];
	}
	if (process.env.CLOZ_ANY_TICKET === "1") {
		console.error("warning: ticket check skipped (CLOZ_ANY_TICKET=1)");
		return 0;
	}
	let bad = false;
	for (let a of args) {
		// a bare word that is not a file or dir = a feature name under .scratch/
		if (!stat(a) && !a.includes("/")) {
			const dir = issuesDir(a);
			if (dir === null) { bad = true; continue; }
			a = dir;
		}
		if (stat(a)?.isDirectory()) {
			const files = tickets(a);
			if (!files.length) { console.log(`${a}: no NN-*.md tickets`); bad = true; }
			for (const f of files) if (!check(f)) bad = true;
		} else if (!check(a)) bad = true;
	}
	if (!bad) return 0;
	console.error("ticket check failed: tickets must come from /to-tickets (see skills/cloz-plan/SKILL.md)");
	return 6;
}

process.stdout.on("error", () => process.exit());
process.exitCode = main(process.argv.slice(2));
