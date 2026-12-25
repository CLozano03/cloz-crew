#!/usr/bin/env bash
# heartbeat.sh [on|off|status] -> no action: one pass over live workers: ping the silent ones, then file ONE decision. Never kills or closes anything.
# Silent = no signal for CLOZ_SILENT_MIN (default 20): newest of progress log, spawn time, worktree edits/commits. Skips workers that
# already reported, are gone (crew-inbox handles those) or wait on a human/agent. Per worker: up to CLOZ_PING_MAX (2) pings, one per
# silent window, then one `whenever` decision. A new signal resets it. State: $CLOZ_DIR/heartbeat/<id> = "pings last_ts". Silent when fine.
# on|off|status: this project's systemd user timer (pass with the orchestrator closed). Always the main checkout, also from a worktree.
set -uo pipefail
here=$(dirname "$(readlink -f "$0")")
if [ $# -gt 0 ]; then
  case $1 in on|off|status) ;; *) echo "usage: cloz-heartbeat [on|off|status]" >&2; exit 2;; esac
  systemctl --user show-environment >/dev/null 2>&1 || { echo "heartbeat: no user systemd here; no timer (the orchestrator still runs the heartbeat while open)" >&2; exit 1; }
  main=$(git worktree list --porcelain) || exit 1; main=${main%%$'\n'*}; main=${main#worktree }
  unit="cloz-heartbeat@$(systemd-escape -p "$main").timer"; units=${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user
  case $1 in
    on) mkdir -p "$units" && cp "$here"/../deploy/cloz-heartbeat@.{service,timer} "$units/" && systemctl --user daemon-reload \
          && systemctl --user enable --now "$unit" || exit 1
        echo "heartbeat timer: on ($main)";;
    off) [ ! -f "$units/cloz-heartbeat@.timer" ] || systemctl --user disable --now "$unit" || exit 1
         echo "heartbeat timer: off ($main)";;
    status) if systemctl --user is-enabled --quiet "$unit" && systemctl --user is-active --quiet "$unit"; then echo "heartbeat timer: on ($main)"
            else echo "heartbeat timer: off (turn on: cloz-heartbeat on)"; fi;;
  esac
  exit 0
fi
. "$here/lib.sh"
win=$(( ${CLOZ_SILENT_MIN:-20} * 60 )); max=${CLOZ_PING_MAX:-2}; now=$(date +%s); H=$CLOZ_DIR/heartbeat; mkdir -p "$H"
dec=$("$here/decide.sh" list --no-sweep --project all 2>/dev/null || echo none)
newest() { local m=0 t; for t in "$@"; do [ "$t" -gt "$m" ] && m=$t; done; echo "$m"; }
for p in "$CLOZ_DIR"/panes/*; do [ -f "$p" ] || continue; id=$(basename "$p")
  [ -s "$CLOZ_DIR/inbox/$id.md" ] && { rm -f "$H/$id"; continue; }
  command -v herdr >/dev/null 2>&1 && worker_gone "$id" && continue
  case $(agent_state "$id") in trabajando) ;; *) continue;; esac
  sig=$(newest "$(stat -c %Y "$p")" "$(stat -c %Y "$CLOZ_DIR/log/$id.log" 2>/dev/null || echo 0)")
  if [ -f "$CLOZ_DIR/wt/$id.env" ] && wp=$(. "$CLOZ_DIR/wt/$id.env"; echo "$path") && [ -d "$wp" ]; then
    ed=$(git -C "$wp" ls-files -mo --exclude-standard 2>/dev/null | head -200 | while read -r f; do stat -c %Y "$wp/$f" 2>/dev/null; done | sort -n | tail -1)
    sig=$(newest "$sig" "${ed:-0}" "$(git -C "$wp" log -1 --format=%ct 2>/dev/null || echo 0)"); fi
  n=0; last=0; [ -f "$H/$id" ] && read -r n last < "$H/$id"
  [ "$sig" -gt "$last" ] && { n=0; last=0; rm -f "$H/$id"; }          # worker moved since the last ping: start over
  [ $(( now - sig )) -ge "$win" ] && [ $(( now - last )) -ge "$win" ] || continue
  if [ "$n" -lt "$max" ]; then
    "$here/send.sh" "$id" "Heartbeat: no signal for $(( (now - sig) / 60 )) min. Still working? Run: cloz-progress $id SIGO \"<one line>\" (or report BLOCKED/DONE)." >/dev/null 2>&1 || true
    echo "$((n + 1)) $now" > "$H/$id"; echo "heartbeat: pinged $id ($((n + 1))/$max)"
  elif [ "$n" -eq "$max" ]; then
    "$here/decide.sh" new --from cloz-heartbeat --worker "$id" --urgency whenever --title "$id silent for $(( (now - sig) / 60 )) min after $max pings" \
      --why "It never answered the heartbeat; it may be stuck or waiting on something nobody sees." --example "herdr agent read $(agent_name "$id") --lines 30" \
      --opt "wait: keep it running" --opt "retry: respawn with the same ticket" --opt "drop: abandon the ticket" --rec wait >/dev/null 2>&1 || true
    echo "$((max + 1)) $now" > "$H/$id"; echo "heartbeat: $id silent, decision filed"
  fi
done
