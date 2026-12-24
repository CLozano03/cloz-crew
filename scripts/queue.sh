#!/usr/bin/env bash
# queue.sh add <root> <role> <skill> <id> <ticket> <reason> | list | drain [--auto]
# Spawns that cloz-spawn could not launch (budget or quota) wait here, oldest first. A drain launches as many as the gates
# now allow, in order, and stops at the first block. `drain` (= `cloz-spawn --drain`) covers every project; `drain --auto`
# (run by an open orchestrator's crew-inbox) only what that orchestrator queued, in any repo (entry .dir = its state dir;
# entries without one: the current repo), and prints at most one line. Nothing drains with no orchestrator open.
# Older than 24 h, or a spawn failing for another reason: the entry stays and files ONE decision, carried out by a later drain.
# The logic is lib/queue.mts, run by Node directly (no build step).
exec node "$(dirname "$(readlink -f "$0")")/lib/run-ts.mjs" queue.mts "$@"
