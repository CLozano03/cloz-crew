#!/usr/bin/env bash
# Living docs stay honest: every cloz-* they name exists, the reference has a row for every command, local links and anchors work.
# History (docs/decisions, research) is not checked. Run: bash tests/docs.test.sh
unset CLOZ_PUSH_URL CLOZ_PUSH_DESKTOP # never a real alert from a test
repo=$(cd "$(dirname "$0")/.." && pwd); T=$(mktemp -d); trap 'rm -rf "$T"' EXIT; fail=0
cat > "$T/check.mjs" <<'JS'
import { execFileSync } from "node:child_process";
import { existsSync, readdirSync, readFileSync } from "node:fs";
import { dirname, join, resolve } from "node:path";
const root = process.argv[2], bad = [];
const read = (f) => readFileSync(join(root, f), "utf8");
const docs = execFileSync("git", ["-C", root, "ls-files", "-co", "--exclude-standard", "*.md", "docs/*.html"], { encoding: "utf8" })
	.split("\n").filter((f) => f && !/^(docs\/(decisions|research)|\.scratch)\//.test(f) && existsSync(join(root, f)));
// what cloz-bootstrap links: one command per script but lib.sh, plus cloz-panel
const commands = readdirSync(join(root, "scripts")).filter((f) => f.endsWith(".sh") && f !== "lib.sh").map((f) => `cloz-${f.slice(0, -3)}`).concat("cloz-panel");
const skills = existsSync(join(root, "skills")) ? readdirSync(join(root, "skills")) : [];
// cloz-* words that are not commands: the repo, the pi package, the old repo name, the Docker volume of docs/DOCKER.md
const known = new Set([...commands, ...skills, "cloz-crew", "cloz-pi", "cloz-skills", "cloz-home"]);
const planned = new Set(["cloz-board", "cloz-mode"]); // proposals, only the roadmap may name them
/** GitHub's anchor of each heading, plus explicit ids. */
function anchors(file) {
	const text = read(file), out = new Set([...text.matchAll(/\b(?:id|name)="([^"]+)"/g)].map((m) => m[1])), seen = {};
	for (const [, h] of text.replace(/^```.*?^```/gms, "").matchAll(/^#{1,6} +(.+?) *#*$/gm)) {
		const slug = h.replace(/\[([^\]]*)\]\([^)]*\)/g, "$1").toLowerCase().replace(/[^\p{L}\p{N}\p{M} _-]/gu, "").replaceAll(" ", "-");
		out.add(seen[slug] ? `${slug}-${seen[slug]}` : slug);
		seen[slug] = (seen[slug] ?? 0) + 1;
	}
	return out;
}
for (const doc of docs) {
	const text = read(doc);
	for (const [name] of text.replace(/#[\w-]+/g, "").matchAll(/(?<![\w.])cloz-[a-z]+(-[a-z]+)*/g))
		if (!known.has(name) && !(doc === "docs/ROADMAP.md" && planned.has(name))) bad.push(`${doc}: names ${name}, which does not exist`);
	const prose = text.replace(/^ *```.*?^ *```/gms, "").replace(/`[^`\n]*`/g, "x");
	const links = doc.endsWith(".html") ? text.matchAll(/(?:href|src)="([^"]+)"/g) : prose.matchAll(/\]\(<?([^)\s>]+)|(?:href|src)="([^"]+)"/g);
	for (const m of links) {
		const link = m[1] ?? m[2];
		if (/^[a-z]+:/i.test(link)) continue;
		const [path, anchor] = link.split("#");
		const target = path ? resolve(root, dirname(doc), decodeURI(path)) : join(root, doc);
		if (!existsSync(target)) bad.push(`${doc}: broken link ${link}`);
		else if (anchor && /\.(md|html)$/.test(target) && !anchors(target.slice(resolve(root).length + 1)).has(decodeURIComponent(anchor)))
			bad.push(`${doc}: broken anchor ${link}`);
	}
}
const ref = read("docs/REFERENCE.md");
for (const c of commands)
	if (!new RegExp(`^\\|[^|\\n]*(?<![\\w-])${c}(?![\\w-])`, "m").test(ref)) bad.push(`docs/REFERENCE.md: no table row for ${c}`);
for (const b of bad) console.log(`FAIL ${b}`);
process.exitCode = bad.length ? 1 : 0;
JS
node "$T/check.mjs" "$repo" || fail=1

# the checker itself fails, once per case (and passes the fixture it starts from)
fixture() { rm -rf "$T/r"; mkdir -p "$T/r/scripts" "$T/r/docs/research"; git init -q "$T/r"; touch "$T/r/scripts/a.sh"
  printf '# Ref\n## Two words\n| `cloz-a` / `cloz-panel` | x |\n[ok](#two-words)\n' > "$T/r/docs/REFERENCE.md"
  echo 'cloz-gone [x](nope.md)' > "$T/r/docs/research/old.md"; }
expect() { # name, expected message ("" = passes)
  local o rc; o=$(node "$T/check.mjs" "$T/r" 2>&1); rc=$?
  if { [ -z "$2" ] && [ $rc = 0 ]; } || { [ -n "$2" ] && [ $rc = 1 ] && grep -qF "$2" <<<"$o"; }; then echo "ok   $1"; else echo "FAIL $1 (exit $rc: $o)"; fail=1; fi; }
fixture; expect "good docs pass, history is ignored" ""
fixture; echo 'run cloz-gone' > "$T/r/README.md"; expect "unknown command" "names cloz-gone"
fixture; touch "$T/r/scripts/b.sh"; echo 'cloz-b' >> "$T/r/docs/REFERENCE.md"; expect "command without a row" "no table row for cloz-b"
fixture; echo '[x](docs/nope.md)' > "$T/r/README.md"; expect "broken link" "broken link docs/nope.md"
fixture; echo '[x](docs/REFERENCE.md#nope)' > "$T/r/README.md"; expect "broken anchor" "broken anchor docs/REFERENCE.md#nope"
exit $fail
