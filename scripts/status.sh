#!/usr/bin/env bash
# status.sh [FEATURE|ISSUES_DIR] [--detail|--json|--changed] -> the human-facing summary of a feature, built ONLY from existing state.
# Not a store (ROADMAP #3 "cloz-board": a view, never the source of truth). The orchestrator pastes this output; it does not write it.
#
# Reads: tickets (.scratch/<feature>/issues/NN-*.md, line "**Blocked by:**" as written by /to-tickets),
#        $CLOZ_DIR/inbox/<id>.md (STATUS), $CLOZ_DIR/panes/<id> (+ herdr, when present), $CLOZ_HOME/queue/*.json,
#        `decide.sh list --no-sweep` (open decisions).
# ISSUES_DIR (a path or a feature name) defaults to: $CLOZ_FEATURE > the only feature > the most recently touched one (noted on stderr).
# A worker belongs to a ticket when its task-id is the ticket basename (no .md), its number NN, or tNN; NN/tNN only when
# cloz-spawn (or the queue) recorded this very ticket for them.
#
# --json also gives per ticket agent_state: trabajando esperando-humano esperando-agente bloqueado listo-para-revisar muerto (null = never spawned).
# Ticket states: DONE REVIEW (DONE, not merged until its review approves) HELD (DONE but its review failed) FAIL BLOCKED RUNNING DEAD QUEUED READY WAITING (see docs/GUIDE.md "cloz-status").
# Output (default, <=3 lines, empty parts omitted):
#   Estado: 2/4 listos · 1 en curso (03) · 1 esperando (04) · 3.21 $     (cost of the workers: ≥ if some run has none, running ones too; --json cost_usd)
#   Necesito de ti: 1 decisión abierta (1 urgente)
#   Siguiente: esperar 03
# Flags: --detail one line per ticket | --json machine form | --changed print nothing when the summary equals the last printed one.
# Exit 0 always on success; 2 on usage errors.
# The logic is lib/status.mts, run by Node directly (no build step).
exec node "$(dirname "$(readlink -f "$0")")/lib/run-ts.mjs" status.mts "$@"
