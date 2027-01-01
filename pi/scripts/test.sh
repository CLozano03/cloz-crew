#!/usr/bin/env bash
# test.sh [test files, relative to pi/]: runs pi/tests against the cloz-pi runtime's node_modules (the repo has none of its own).
# Writes nothing in the repo: runtime-modules.mjs tells node where the packages are.
# Override the runtime location with CLOZPI_RUNTIME=<path to a node_modules dir>.
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
rt="${CLOZPI_RUNTIME:-$HOME/.cloz-pi/runtime/node_modules}"
[ -d "$rt/@earendil-works" ] || { echo "cloz-pi runtime not found at $rt (run ../install.sh, or set CLOZPI_RUNTIME)" >&2; exit 1; }
CLOZPI_RUNTIME=$(cd "$rt" && pwd); export CLOZPI_RUNTIME
export CLOZ_PI_PREFS=/nonexistent/pi.json CLOZ_PROFILES_DIR=/nonexistent/profiles # never your own choices
unset CLOZ_WORKER # run from a worker shell, the guard would refuse where these tests expect a dialog
cd "$here" && exec node --import "$here/scripts/runtime-modules.mjs" --test "${@:-tests}"
