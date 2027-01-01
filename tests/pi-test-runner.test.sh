#!/usr/bin/env bash
# pi/scripts/test.sh finds the runtime's packages with leftovers in pi/node_modules and with two runs at once, and writes nothing there.
# Run: bash tests/pi-test-runner.test.sh
unset CLOZ_PUSH_URL CLOZ_PUSH_DESKTOP # never a real alert from a test
set -u
R=$(cd "$(dirname "$0")/.." && pwd); T=$(mktemp -d); trap 'rm -rf "$T"' EXIT; fail=0
ok() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }
# a fake runtime: no install needed
p=$T/rt/node_modules/@earendil-works/x; mkdir -p "$p" "$T/pi/tests" "$T/pi/node_modules/.vite"
echo '{"name":"@earendil-works/x","type":"module","exports":"./i.js"}' > "$p/package.json"
echo 'export const a = 1;' > "$p/i.js"; echo 'export const b = 2;' > "$p/inner.js"
cp -r "$R/pi/scripts" "$T/pi/"
cat > "$T/pi/tests/x.test.ts" <<'X'
import { test } from "node:test";
import assert from "node:assert/strict";
import { a } from "@earendil-works/x";
import { b } from "../node_modules/@earendil-works/x/inner.js";
test("both", async () => { await new Promise((r) => setTimeout(r, 300)); assert.equal(a + b, 3); });
X
echo 'import "@earendil-works/gone";' > "$T/pi/tests/bad.ts"
run() { CLOZPI_RUNTIME=$T/rt/node_modules "$T/pi/scripts/test.sh" "$1" > "$T/$2" 2>&1; }
run tests/x.test.ts 1 & one=$!; run tests/x.test.ts 2; two=$?; wait $one; one=$?
ok "two runs at once pass, with leftovers there" '[ $one$two = 00 ] || { cat "$T/1"; false; }'
ok "nothing is written in pi/node_modules" '[ "$(ls -A "$T/pi/node_modules")" = .vite ]'
run tests/bad.ts 3; rc=$?
ok "a package that is nowhere still fails, by its name" '[ $rc != 0 ] && grep -q "@earendil-works/gone" "$T/3"'
exit $fail
