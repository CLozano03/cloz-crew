# msglog FROM TO KIND REASON [REF] [STATUS=pending] -> append one JSON line to $CLOZ_DIR/messages.jsonl (append-only; best effort).
msglog() {
  local d=${CLOZ_DIR:-}; [ -n "$d" ] || return 0
  jq -cn --arg ts "$(date -Is)" --arg from "$1" --arg to "$2" --arg kind "$3" --arg reason "$(printf %s "$4" | head -1 | cut -c1-200)" \
    --arg ref "${5:-}" --arg status "${6:-pending}" '{ts:$ts,from:$from,to:$to,kind:$kind,reason:$reason,ref:$ref,status:$status}' >> "$d/messages.jsonl" 2>/dev/null || true; }
