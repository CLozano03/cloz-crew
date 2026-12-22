#!/usr/bin/env bash
# decide.sh new|list|show|answer|sweep -> ONE global decision inbox for every agent/project (the human reads only this).
#   new --from A --title T [--type decision|approval|info] [--urgency now|today|whenever] [--project P] [--ctx TEXT]
#       [--why TEXT] [--example TEXT] --opt "A: ..." --opt "B: ..." [--rec A] [--default TEXT] [--worker NAME] [--expires HOURS] [--supersedes ID] [--preview FILE]
#       type decision = pick an option (>=2 --opt); approval = yes/no on an artifact (--preview FILE = exact text/diff to show);
#       info = FYI the human acks (no options). --expires defaults to now:none, today:24h, whenever:72h.
#   list [--all] [--no-sweep] [--project P]   open decisions, most urgent first; runs `sweep` first
#   pending [--json] [--project P]  open decisions as an ask_user_question payload (what cloz-await prints)
#   (list/pending show only decisions of --project P, default = current repo's name; unscoped ones always; P=all shows everything)
#   show <id>                   whole file
#   answer <id> TEXT            records the answer, moves it to done/, and messages the asking worker (cloz-send) if it is alive
#   score <id>                  asks jevos "does this need a human?" (also run by `new`, best effort). >=0.9 mark `escalation: act`,
#                               <=0.1 mark `escalation: ignore`, between or jevos down -> untouched (human form). Never closes/approves.
#                               Every input, score, outcome -> $CLOZ_HOME/decisions/log.jsonl. CLOZ_JEVOS_CMD overrides jevos.sh (tests).
#   sweep                       past expiry: urgency whenever + a default -> answered with the default; anything else -> marked STALE.
#                               Also marks STALE (+ stale_reason) when its worker's pane record is left but the agent is gone, or the worker
#                               reported DONE after asking. A STALE one created 3+ days ago is archived (done/, status: unanswered; not one expired
#                               with a default). Never answers or decides by itself.
#   --why/--example: one short line each, shown before the question by `pending --json` (batches of <=4; stale ones grouped in one question).
set -euo pipefail
here=$(dirname "$(readlink -f "$0")")
. "$here/lib/names.sh"
. "$here/lib/agent-state.sh"; . "$here/lib/jevos-score.sh"; . "$here/lib/msglog.sh"
logdir() { [ -n "${CLOZ_DIR:-}" ] || CLOZ_DIR=$(. "$here/lib.sh" >/dev/null 2>&1 && printf %s "$CLOZ_DIR") || CLOZ_DIR=; }
D="${CLOZ_HOME:-$HOME/.local/state/cloz}/decisions"; mkdir -p "$D/done"
cur_project() { basename "$(git rev-parse --show-toplevel 2>/dev/null || pwd)"; }
scope() { # PROJECT file...: keep decisions of PROJECT (or unscoped "none"); PROJECT=all keeps everything
  local p=$1 f q; shift; for f in "$@"; do q=$(get "$f" project); { [ "$p" = all ] || [ -z "$q" ] || [ "$q" = none ] || [ "$q" = "$p" ]; } && echo "$f"; done; true; }
# A decision is header, ---, body, footer. State lives in the header only (body lines are just text).
get() { sed -n "/^---\$/q;s/^$2: //p" "$1" | head -1; }
foot() { sed -n "s/^$2: //p" "$1" | tail -1; } # recommended / default_if_ignored follow the body
has() { [ -n "$(get "$1" "$2")" ]; }
set_status() { sed -i "1,/^---\$/s/^status: open/status: $2/" "$1"; }
notify() { # id worker: tell the asker its answer is ready (best effort; the answer file is the source of truth)
  [ -n "${CLOZ_DIR:-}" ] || CLOZ_DIR=$(. "$here/lib.sh" >/dev/null 2>&1 && printf %s "$CLOZ_DIR") || CLOZ_DIR= # agents/<id> holds the <profile>-<id> name
  [ -n "${2:-}" ] && [ "$2" != none ] && herdr agent get "$(agent_name "$2")" >/dev/null 2>&1 \
    && CLOZ_MSG_REF=$1 "$here/send.sh" "$2" "decision $1 answered; read $D/done/$1.md and continue" || true; }
close() { # id text by
  local f="$D/$1.md"; set_status "$f" answered
  { echo "answer: $2"; echo "answered_by: $3"; echo "answered: $(date -Is)"; } >> "$f"; mv "$f" "$D/done/"
  logdir; local w; w=$(get "$D/done/$1.md" worker); msglog human "${w:-$(get "$D/done/$1.md" from)}" decision "$2" "$1"; msglog "$(get "$D/done/$1.md" from)" human decision "$(get "$D/done/$1.md" title)" "$1" read
  notify "$1" "$(get "$D/done/$1.md" worker)"; }
mark_stale() { has "$1" stale || sed -i "0,/^---\$/s//stale: yes\nstale_reason: $2\n---/" "$1"; }
sweep() {
  shopt -s nullglob; local now f id exp def urg; now=$(date +%s); logdir
  for f in "$D"/*.md; do
    id=$(basename "$f" .md); urg=$(get "$f" urgency); def=$(foot "$f" default_if_ignored); exp=$(get "$f" expires_at)
    if [ -n "$exp" ] && [ "$exp" != none ] && [ "$now" -ge "$exp" ]; then
      if [ "$urg" = whenever ] && [ -n "$def" ] && [ "$def" != none ]; then
        close "$id" "DEFAULT (expired, nobody answered): $def" default; echo "sweep: $id answered with its default" >&2
      else mark_stale "$f" expired; [ -n "$def" ] && [ "$def" != none ] || archive "$f"; fi
      continue; fi
    stale_by_worker "$f"; archive "$f"
  done; }
stale_by_worker() { # file: mark STALE when its worker is gone or reported DONE after asking
    local f=$1 w c r
    [ -n "${CLOZ_DIR:-}" ] || return 0; w=$(get "$f" worker); [ -n "$w" ] && [ "$w" != none ] || return 0
    c=$(date -d "$(get "$f" created)" +%s 2>/dev/null || date +%s)
    r=$CLOZ_DIR/inbox/$w.md   # DONE written after the question was asked: the question is moot
    if [ -s "$r" ] && [ "$(stat -c %Y "$r")" -gt "$c" ] && [ "$(sed -n 's/^STATUS: *\([A-Z]*\).*/\1/p' "$r" | head -1)" = DONE ]; then mark_stale "$f" "worker $w reported DONE"
    # panes/<w> only exists for spawned workers (finish.sh removes it); herdr missing = cannot tell, so skip
    elif [ -f "$CLOZ_DIR/panes/$w" ] && command -v herdr >/dev/null 2>&1 && worker_gone "$w"; then mark_stale "$f" "worker $w gone"; fi; }
archive() { # file: a STALE decision created 3+ days ago leaves the list, unanswered (no message, no answer recorded)
  local c; has "$1" stale || return 0
  c=$(get "$1" created); [[ $c == ????-??-??T* ]] && c=$(date -d "$c" +%s 2>/dev/null) || return 0
  [ $(( $(date +%s) - c )) -ge $((3*86400)) ] || return 0
  set_status "$1" unanswered; mv "$1" "$D/done/"; echo "sweep: $(basename "$1" .md) archived unanswered" >&2; }
score() { # id: shadow-score an open decision; mark or leave, never close. Always returns 0.
  local f="$D/$1.md" input sc out=human
  [ -f "$f" ] || { echo "no open decision $1" >&2; return 1; }
  input="$(get "$f" title) | $(sed -n '/^---$/,/^options:/p' "$f" | sed '1d;$d' | tr '\n' ' ')"
  sc=$(jevos_score "$input" "Does this decision need a human to decide?"); [ -n "$sc" ] || out=skipped
  if [ -n "$sc" ]; then
    if awk "BEGIN{exit !($sc>=0.9)}"; then out=act; elif awk "BEGIN{exit !($sc<=0.1)}"; then out=ignore; fi
    if [ "$out" != human ] && ! has "$f" escalation; then sed -i "0,/^---\$/s//escalation: $out\n---/" "$f"; fi
  fi
  jq -nc --arg ts "$(date -Is)" --arg id "$1" --arg input "$input" --arg score "$sc" --arg outcome "$out" \
    '{ts:$ts,id:$id,input:$input,score:(if $score=="" then null else ($score|tonumber) end),outcome:$outcome}' >> "$D/log.jsonl" || true
  return 0; }
cmd=${1:-}; shift || true
case $cmd in
new)
  from= title= urg=today proj= ctx= rec= def= type=decision worker= hrs= sup= prev= why= ex= opts=()
  while [ $# -gt 0 ]; do case $1 in
    --from) from=$2;; --title) title=$2;; --urgency) urg=$2;; --project) proj=$2;; --type) type=$2;; --worker) worker=$2;;
    --ctx) ctx=$2;; --opt) opts+=("$2");; --rec) rec=$2;; --default) def=$2;; --expires) hrs=$2;; --supersedes) sup=$2;; --preview) prev=$2;; --why) why=$2;; --example) ex=$2;;
    *) echo "unknown flag $1" >&2; exit 2;; esac; shift 2; done
  [ -n "$proj" ] || proj=$(cur_project)
  [ -n "$from" ] && [ -n "$title" ] || { echo "need --from and --title" >&2; exit 2; }
  case $urg in now|today|whenever) ;; *) echo "urgency must be now|today|whenever" >&2; exit 2;; esac
  case $type in
    decision) [ ${#opts[@]} -ge 2 ] || { echo "decision needs >=2 --opt" >&2; exit 2; } ;;
    approval) [ -f "$prev" ] || { echo "approval needs --preview FILE (the exact artifact to approve)" >&2; exit 2; }
              [ ${#opts[@]} -ge 2 ] || opts=("approve: go ahead as shown" "reject: do not") ;;
    info) [ ${#opts[@]} -ge 1 ] || opts=("ack: seen") ;;
    *) echo "type must be decision|approval|info" >&2; exit 2;; esac
  [ -n "$hrs" ] || case $urg in now) hrs=none;; today) hrs=24;; whenever) hrs=72;; esac
  exp=none; [ "$hrs" = none ] || exp=$(( $(date +%s) + hrs*3600 ))
  id=$(date +%Y%m%d-%H%M%S)-$from-$RANDOM
  if [ -n "$sup" ] && [ -f "$D/$sup.md" ]; then   # newer decision replaces an older open one
    set_status "$D/$sup.md" superseded; echo "superseded_by: $id" >> "$D/$sup.md"; mv "$D/$sup.md" "$D/done/"; fi
  { echo "id: $id"; echo "from: $from"; echo "worker: ${worker:-$from}"; echo "type: $type"; echo "project: ${proj:-$(cur_project)}"
    echo "urgency: $urg"; echo "status: open"; echo "created: $(date -Is)"; echo "expires_at: $exp"
    echo "preview: ${prev:+$(readlink -f "$prev")}"; echo "why: $why"; echo "example: $ex"; echo "title: $title"; echo "---"
    echo "$ctx"; echo; echo "options:"; printf -- '- %s\n' "${opts[@]}"
    echo "recommended: ${rec:-none}"; echo "default_if_ignored: ${def:-none}"; } > "$D/$id.md"
  logdir; msglog "$from" human decision "$title" "$id"
  score "$id" || true
  "$(dirname "$(readlink -f "$0")")/emit.sh" decision.opened id="$id" worker="${worker:-$from}" title="$title" urgency="$urg" kind="$type"
  echo "$id";;
list)
  all=0; sw=1; proj=$(cur_project); while [ $# -gt 0 ]; do case $1 in --all) all=1;; --no-sweep) sw=0;; --project) proj=${2:?project}; shift;; esac; shift; done
  [ "$sw" = 1 ] && sweep
  shopt -s nullglob; files=("$D"/*.md); [ "$all" = 1 ] && files+=("$D"/done/*.md)
  mapfile -t files < <(scope "$proj" "${files[@]}")
  [ ${#files[@]} = 0 ] && { echo none; exit 0; }
  for f in "${files[@]}"; do
    u=$(get "$f" urgency); r=3; case $u in now) r=1;; today) r=2;; esac
    st=""; has "$f" stale && st=" STALE"; s=$(get "$f" status); [ "$s" = open ] || st="$st $s"
    echo "$r $(basename "$f" .md) [$u/$(get "$f" type || true)$st] $(get "$f" from): $(get "$f" title)"
  done | sort | cut -d' ' -f2- | sed 's#/]#/decision]#';;
pending) # open decisions as ONE ready-to-use ask_user_question payload (--json), else a one-line-per-decision text. Prints nothing when none.
  json=0; proj=$(cur_project); while [ $# -gt 0 ]; do case $1 in --json) json=1;; --project) proj=${2:?project}; shift;; esac; shift; done
  sweep; shopt -s nullglob; fs=("$D"/*.md); mapfile -t fs < <(scope "$proj" "${fs[@]}"); [ ${#fs[@]} = 0 ] && exit 0
  if [ "$json" = 1 ]; then
    echo "NOTIFY HUMAN: ${#fs[@]} pending worker decision(s) -- ask_user_question NOW (one call per line below), then cloz-decide answer <id> \"<choice>\"; for the STALE group answer each id \"obsolete\" if dismissed"
    st=(); for f in "${fs[@]}"; do has "$f" stale && st+=("$f"); done
    {
    for f in "${fs[@]}"; do has "$f" stale && continue
      jq -Rn --arg id "$(basename "$f" .md)" --arg title "$(get "$f" title)" --arg rec "$(foot "$f" recommended)" --arg prev "$(get "$f" preview)" \
        --arg why "$(get "$f" why)" --arg ex "$(get "$f" example)" --rawfile body <(sed -n '/^options:/,/^recommended:/p' "$f") \
        '{id:$id,question:([$title,(if $why!="" then "Why: "+$why else empty end),(if $ex!="" then "Example: "+$ex else empty end)]|join("\n")),
          header:"Decision",multiSelect:false,preview:$prev,
          options:([$body|split("\n")[]|select(startswith("- "))|ltrimstr("- ")]|map({label:(split(": ")[0]),description:.}))}
         | .options|=map(if .label==$rec then .label+=" (Recommended)" else . end)'
    done
    if [ ${#st[@]} -gt 0 ]; then   # all obsolete ones in ONE question
      for f in "${st[@]}"; do echo "$(basename "$f" .md): $(get "$f" title) [$(get "$f" stale_reason)]"; done | jq -Rn '[inputs] as $l
        | {id:"stale",question:("Obsolete decisions, dismiss them?\n"+($l|join("\n"))),header:"Stale",multiSelect:false,preview:"",
           options:[{label:"dismiss (Recommended)",description:"answer each \"obsolete\""},{label:"keep",description:"leave them open"}]}'
    fi
    } | jq -sc '. as $q | [range(0; length; 4) as $i | {questions: $q[$i:$i+4]}] | .[]'
  else for f in "${fs[@]}"; do echo "$(basename "$f" .md): $(get "$f" title)"; done; fi;;
show) f="$D/${1:?id}.md"; [ -f "$f" ] || f="$D/done/$1.md"; [ -f "$f" ] || { echo "no decision $1" >&2; exit 1; }; cat "$f";;
answer)
  [ -f "$D/${1:?id}.md" ] || { echo "no open decision $1" >&2; exit 1; }
  close "$1" "${2:?text}" human; echo "ok";;
score) score "${1:?id}"; echo "ok";;
mark) f="$D/${1:?id}.md"; [ -f "$f" ] || { echo "no open decision $1" >&2; exit 1; }
  case ${2:?act|ignore} in act|ignore) ;; *) echo "mark must be act|ignore" >&2; exit 2;; esac
  has "$f" escalation || sed -i "0,/^---\$/s//escalation: $2\n---/" "$f"; echo "ok";;
sweep) sweep;;
*) sed -n '2,21p' "$0"; exit 2;;
esac
