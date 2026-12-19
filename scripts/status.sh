#!/usr/bin/env bash
# status.sh [FEATURE|ISSUES_DIR] [--detail|--json|--changed] -> the human-facing summary of a feature, built ONLY from existing state.
# Not a store (ROADMAP #3 "cloz-board": a view, never the source of truth). The orchestrator pastes this output; it does not write it.
#
# Reads: tickets (.scratch/<feature>/issues/NN-*.md, line "**Blocked by:**" as written by /to-tickets),
#        $CLOZ_DIR/inbox/<id>.md (STATUS), $CLOZ_DIR/panes/<id> (+ herdr, when present), $CLOZ_HOME/queue/*.json,
#        `decide.sh list --no-sweep` (open decisions).
# ISSUES_DIR (a path or a feature name) defaults to: $CLOZ_FEATURE > the only feature > the most recently touched one (noted on stderr).
# A worker belongs to a ticket when its task-id is the ticket basename (no .md), its number NN, or tNN.
#
# --json also gives per ticket agent_state: trabajando esperando-humano esperando-agente bloqueado listo-para-revisar muerto (null = never spawned).
# Ticket states: DONE FAIL BLOCKED RUNNING DEAD QUEUED READY WAITING (see docs/GUIDE.md "cloz-status").
# Output (default, <=3 lines, empty parts omitted):
#   Estado: 2/4 listos · 1 en curso (03) · 1 esperando (04)
#   Necesito de ti: 1 decisión abierta (1 urgente)
#   Siguiente: esperar 03
# Flags: --detail one line per ticket | --json machine form | --changed print nothing when the summary equals the last printed one.
# Exit 0 always on success; 2 on usage errors.
set -euo pipefail
here=$(dirname "$(readlink -f "$0")")
. "$here/lib.sh"
mode=summary dir=
for a in "$@"; do case $a in
  --detail) mode=detail;; --json) mode=json;; --changed) mode=changed;;
  -h|--help) sed -n '2,18p' "$0"; exit 0;;
  -*) echo "unknown flag $a" >&2; exit 2;;
  *) dir=$a;; esac; done
dir=$(current_issues_dir "$dir") || exit 2
[ -d "$dir" ] || { echo "not a directory: $dir" >&2; exit 2; }
Q="${CLOZ_HOME:-$HOME/.local/state/cloz}/queue"

queued() { # id -> true when queued for THIS project
  local f; for f in "$Q"/*.json; do
    [ -f "$f" ] && [ "$(jq -r .id "$f")" = "$1" ] && [ "$(jq -r .root "$f")" = "$root" ] && return 0; done; return 1; }

# worker_state <ticket-basename> <NN> -> "<STATE> <worker-id>" for the first candidate id that has any trace, else "NONE -"
worker_state() {
  local id st
  for id in "$1" "$2" "t$2"; do
    if [ -s "$CLOZ_DIR/inbox/$id.md" ]; then
      st=$(sed -n 's/^STATUS: *\([A-Z]*\).*/\1/p' "$CLOZ_DIR/inbox/$id.md" | head -1)
      case $st in DONE|FAIL|BLOCKED) echo "$st $id";; *) echo "RUNNING $id";; esac; return; fi
    if queued "$id"; then echo "QUEUED $id"; return; fi
    if [ -f "$CLOZ_DIR/panes/$id" ]; then
      if command -v herdr >/dev/null 2>&1 && [ "${HERDR_ENV:-}" = 1 ] && worker_gone "$id"
      then echo "DEAD $id"; else echo "RUNNING $id"; fi; return; fi
  done
  echo "NONE -"; }

dec=$("$here/decide.sh" list --no-sweep 2>/dev/null || echo none)
# agent_state <ticket-basename> <NN> -> one of trabajando esperando-humano esperando-agente bloqueado listo-para-revisar muerto, or "" when
# no agent was ever spawned for the ticket (no report, pane or agents/ record). Order: report > pane liveness > open decision > pending message.
MSGS="$CLOZ_DIR/messages.jsonl"
agent_state() {
  local id st="" a
  for id in "$1" "$2" "t$2"; do
    if [ -s "$CLOZ_DIR/inbox/$id.md" ]; then
      st=$(sed -n 's/^STATUS: *\([A-Z]*\).*/\1/p' "$CLOZ_DIR/inbox/$id.md" | head -1)
      if [ "$st" = DONE ] && [ "$(sed -n 's/^STATUS: *\([A-Z]*\).*/\1/p' "$CLOZ_DIR/inbox/$id-review.md" 2>/dev/null | head -1)" = DONE ]; then continue; fi # reviewed: nothing left to review
      case $st in DONE) echo listo-para-revisar;; FAIL|BLOCKED) echo bloqueado;; *) echo trabajando;; esac; return; fi
    if [ -f "$CLOZ_DIR/panes/$id" ]; then
      if command -v herdr >/dev/null 2>&1 && [ "${HERDR_ENV:-}" = 1 ] && worker_gone "$id"; then echo muerto; return; fi
      a=$(agent_name "$id")
      if echo "$dec" | grep -Eq "\] ($id|$a): "; then echo esperando-humano; return; fi
      if [ -s "$MSGS" ] && jq -rs --arg a "$a" --arg i "$id" '[.[]|select((.from==$a or .from==$i) and .to=="human" and .status=="pending")]|length' "$MSGS" | grep -qv '^0$'; then
        echo esperando-humano; return; fi
      if [ -s "$MSGS" ] && jq -rs --arg a "$a" --arg i "$id" '[.[]|select((.from==$a or .from==$i) and .to!="human" and .status=="pending")]|length' "$MSGS" | grep -qv '^0$'; then
        echo esperando-agente; return; fi
      echo trabajando; return; fi
    [ -e "$CLOZ_DIR/agents/$id" ] && { echo muerto; return; }
  done; }

last() { tail -1 "$CLOZ_DIR/log/$1.log" 2>/dev/null || true; } # worker's latest progress line (cloz-progress)
declare -A state nn blockers
order=()
for f in "$dir"/[0-9]*.md; do
  [ -f "$f" ] || continue
  b=$(basename "$f" .md); n=${b%%[!0-9]*}; order+=("$b"); nn[$b]=$n
  line=$(grep -i -m1 'blocked by' "$f" || true)
  if [ -z "$line" ] || echo "$line" | grep -qi 'none'; then blockers[$b]=""
  else blockers[$b]=$(echo "${line#*:}" | grep -oE '\b[0-9]{2}\b' | sort -u | tr '\n' ' '); fi
done
[ ${#order[@]} -gt 0 ] || { echo "no tickets (NN-*.md) in $dir" >&2; exit 2; }

declare -A worker bynum
for b in "${order[@]}"; do read -r s w <<<"$(worker_state "$b" "${nn[$b]}")"; state[$b]=$s; worker[$b]=$w; bynum[${nn[$b]}]=$b; done
# No worker yet: READY when every blocker is DONE (blockers that match no ticket are ignored), else WAITING.
for b in "${order[@]}"; do
  [ "${state[$b]}" = NONE ] || continue
  state[$b]=READY
  for n in ${blockers[$b]}; do x=${bynum[$n]:-}; [ -n "$x" ] && [ "${state[$x]}" != DONE ] && { state[$b]=WAITING; break; }; done
done
# One pass is enough: READY/WAITING are never DONE, so a blocker's own READY/WAITING outcome cannot flip another ticket's.

ids() { local s=$1 out=() b; for b in "${order[@]}"; do [ "${state[$b]}" = "$s" ] && out+=("${nn[$b]}"); done; echo "${out[*]}"; }
cnt() { local s=$1 c=0 b; for b in "${order[@]}"; do [ "${state[$b]}" = "$s" ] && c=$((c+1)); done; echo "$c"; }
join() { echo "$*" | sed 's/ /, /g'; }

if [ "$dec" = none ]; then ndec=0 nurg=0; else ndec=$(echo "$dec" | wc -l); nurg=$(echo "$dec" | grep -c '\[now/' || true); fi

total=${#order[@]}; done_n=$(cnt DONE)
case $mode in
json)
  for b in "${order[@]}"; do jq -cn --arg as "$(agent_state "$b" "${nn[$b]}")" --arg t "$b" --arg s "${state[$b]}" --arg w "${worker[$b]}" --arg bl "${blockers[$b]}" --arg l "$(last "${worker[$b]}")" \
    '{ticket:$t,state:$s,agent_state:(if $as=="" then null else $as end),worker:(if $w=="-" then null else $w end),last:(if $l=="" then null else $l end),blocked_by:($bl|split(" ")|map(select(length>0)))}'; done \
    | jq -sc --argjson d "$done_n" --argjson n "$total" --argjson dec "$ndec" --argjson urg "$nurg" \
      '{done:$d,total:$n,open_decisions:$dec,urgent_decisions:$urg,tickets:.}';;
detail)
  for b in "${order[@]}"; do
    printf '%s\t%s\t%s\t%s\n' "$b" "${state[$b]}" "${worker[$b]}" "${blockers[$b]:+blocked-by: ${blockers[$b]}}$(last "${worker[$b]}")"; done | column -t -s $'\t'
  echo "open decisions: $ndec ($nurg urgent)";;
*)
  parts=("$done_n/$total listos")
  for s in RUNNING:"en curso" FAIL:"fallidos" BLOCKED:"bloqueados (worker)" DEAD:"muertos sin reporte" QUEUED:"en cola" WAITING:"esperando"; do
    k=${s%%:*}; label=${s#*:}; [ "$(cnt "$k")" = 0 ] || parts+=("$(cnt "$k") $label ($(join "$(ids "$k")"))"); done
  out="Estado: ${parts[0]}"; for p in "${parts[@]:1}"; do out+=" · $p"; done
  need=()
  [ "$ndec" = 0 ] || need+=("$ndec decisión(es) abierta(s)$([ "$nurg" = 0 ] || echo " ($nurg urgente)")")
  for s in FAIL:"fallidos" BLOCKED:"bloqueados" DEAD:"muertos" QUEUED:"en cola (presupuesto/cuota)"; do
    k=${s%%:*}; [ "$(cnt "$k")" = 0 ] || need+=("${s#*:} $(join "$(ids "$k")")"); done
  out+=$'\n'; [ ${#need[@]} = 0 ] || { out+="Necesito de ti: $(printf '%s; ' "${need[@]}" | sed 's/; $//')"; out+=$'\n'; }
  if [ "$done_n" = "$total" ]; then nxt="todo listo: /code-review y reporte final"
  elif [ "$(cnt READY)" != 0 ]; then nxt="lanzar $(join "$(ids READY)") (cloz-spawn)"
  elif [ "$(cnt RUNNING)" != 0 ]; then nxt="esperar $(join "$(ids RUNNING)")"
  else nxt="nada que lanzar: se necesita tu respuesta arriba"; fi
  out+="Siguiente: $nxt"
  if [ "$mode" = changed ]; then
    h=$(printf '%s' "$out" | cksum); last="$CLOZ_DIR/status.last"
    [ "$(cat "$last" 2>/dev/null || true)" = "$h" ] && exit 0; echo "$h" > "$last"
  fi
  echo "$out";;
esac
