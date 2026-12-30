#!/usr/bin/env bash
# cloz-finish: LangGraph from one bundle, or from node_modules without a usable one. Run: tests/finish-graph-bundle.test.sh
. "$(dirname "$0")/finish-graph.setup.sh"
# two copies of the scripts over the same packages: "bundle" has one, "plain" has none
for c in plain bundle; do
  mkdir -p "$T/$c/scripts/lib/graph/node_modules"; cp -r "$R/rules" "$R/profiles" "$T/$c/"; (cd "$R" && tar c --exclude=node_modules scripts) | tar x -C "$T/$c"
  ln -s "$R"/scripts/lib/graph/node_modules/* "$T/$c/scripts/lib/graph/node_modules/"
done
node "$T/bundle/scripts/lib/graph/bundle.mjs" || exit 1
# every LangGraph file a finish loads goes to $LOADED
cat > "$T/loaded.mjs" <<'JS'
import { appendFileSync } from "node:fs";
import { registerHooks } from "node:module";
registerHooks({ load(url, context, next) {
	if (/\/(\.cloz|@langchain)\//.test(url)) appendFileSync(process.env.LOADED, `${url}\n`);
	return next(url, context);
} });
JS
fin() { LOADED=$W/loaded NODE_OPTIONS=--import=$T/loaded.mjs "$T/$1/scripts/finish.sh" "$2" 2>&1; }
only_bundle() { grep -q '/\.cloz/' "$W/loaded" && ! grep -q '/@langchain/' "$W/loaded"; }
only_modules() { grep -q '/@langchain/' "$W/loaded" && ! grep -q '/\.cloz/' "$W/loaded"; }
# a thread saved by $1 (waiting for the review's report) is resumed by $2, which merges
across() {
  W=$T/$1-$2; fixture implement
  out=$(fin $1 01-w); ok "$1: keeps the work for review" 'grep -q "^IN REVIEW: 01-w" <<<"$out" && only_'"$3"
  rm "$W/loaded"; report 01-w-review DONE
  out=$(fin $2 01-w-review); ok "$2 resumes the thread of $1 and merges" 'merged && only_'"$4"
}
across plain bundle modules bundle
across bundle plain bundle modules
echo >> "$T/bundle/scripts/lib/graph/package-lock.json"
W=$T/stale; fixture implement
out=$(fin bundle 01-w); ok "a bundle made from another lock file is not loaded" 'grep -q "^IN REVIEW: 01-w" <<<"$out" && only_modules'
node "$T/bundle/scripts/lib/graph/bundle.mjs" || exit 1
for f in "$T"/bundle/scripts/lib/graph/node_modules/.cloz/*; do echo '(' > "$f"; done
rm "$W/loaded"; report 01-w-review DONE; out=$(fin bundle 01-w-review); ok "a broken bundle: node_modules is loaded" 'merged && grep -q "/@langchain/" "$W/loaded"'
exit $fail
