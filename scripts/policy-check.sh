#!/usr/bin/env bash
# policy-check.sh <task-id> -> exit 0 clean or warnings only, 7 on any blocking hit (one line per hit:
# "<rule>: <where>: <text>", prefixed "warn: " when the rule file says "level: warn"; missing or unknown level blocks).
# Scans the worker report ($CLOZ_DIR/inbox/<id>.md) and the worker diff (working tree vs ${CLOZ_BASE:-HEAD}, untracked files
# included; rules/, tests/, pi/tests/, .scratch/ plans and .pi/ session logs are skipped) against rules/*.rule, plus the ticket scope: if .scratch/*/issues/<id>.md has a
# "Scope:" line (comma/space separated paths or globs; a dir prefix covers its files), changed files outside it are hits.
# No-worktree workers: $CLOZ_DIR/base-<id> (written by spawn.sh) is the base when CLOZ_BASE is unset.
# Rule matching is limited to 5 s (a backtracking pattern): past it, it blocks.
# Blocks too (never clean by mistake): a rule that cannot be read, a pattern outside what means the same in `grep -Ei` and
# JavaScript (lib/ere.mts), a failing git command. jevos scores are logged in the background.
# Deterministic only; never deletes anything. CLOZ_RULES overrides the rules dir (tests).
# The logic is lib/policy.mts, run by Node directly (no build step).
set -uo pipefail
here=$(dirname "$(readlink -f "$0")")
: "${1:?usage: policy-check.sh <task-id>}"
. "$here/lib.sh"
export CLOZ_DIR root
exec node "$here/lib/run-ts.mjs" policy.mts "$1"
