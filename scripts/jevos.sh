#!/usr/bin/env bash
# jevos.sh install|status|ask -> local decision model (jevos, MIT, CPU only) on 127.0.0.1:8017. Free, no provider, no API key.
#   install              download + sha256-verify jevos-v5 into $JEVOS_HOME, link config/jevos.service and `systemctl --user enable --now` it.
#                        Idempotent. ~650 MB the first time. Skipped when CLOZ_SKIP_JEVOS=1.
#   status               service state and port
#   ask STATE QUESTION   probability (0..1) that QUESTION is "yes" for STATE, e.g.  cloz-jevos ask "ticket t09 DONE" "Is the work finished?"
set -euo pipefail
here=$(dirname "$(readlink -f "$0")")
H="${JEVOS_HOME:-$HOME/.local/share/jevos}"; URL=${JEVOS_URL:-http://127.0.0.1:8017}
REL="https://github.com/feder-cr/jev/releases/download/jevos-v5"
case "${1:-}" in
install)
  [ "${CLOZ_SKIP_JEVOS:-0}" = 1 ] && { echo "jevos: skipped (CLOZ_SKIP_JEVOS=1)"; exit 0; }
  command -v systemctl >/dev/null || { echo "jevos: no systemctl; run $H/jev/jev serve yourself" >&2; exit 0; }
  if [ ! -x "$H/jev/jev" ] || [ ! -f "$H/jev/model/model.json" ]; then
    mkdir -p "$H"; cd "$H"
    for f in jev-linux-x64.tar.gz jevos-v5-openvino-int8.zip SHA256SUMS.txt; do [ -f "$f" ] || curl -fL -o "$f" "$REL/$f"; done
    grep -E "jev-linux-x64.tar.gz|openvino-int8" SHA256SUMS.txt | sha256sum -c -
    tar -xzf jev-linux-x64.tar.gz; (cd jev && unzip -qo ../jevos-v5-openvino-int8.zip)
  fi
  mkdir -p ~/.config/systemd/user; rm -f ~/.config/systemd/user/jevos.service
  systemctl --user enable "$here/../config/jevos.service" >/dev/null
  systemctl --user daemon-reload; systemctl --user restart jevos
  echo "jevos: enabled and started ($URL)";;
status) echo "service: $(systemctl --user is-active jevos 2>&1 || true) · enabled: $(systemctl --user is-enabled jevos 2>&1 || true) · $URL";;
ask)
  s=${2:?state}; q=${3:?question}
  jq -n --arg s "$s" --arg q "$q" '{model:"jev-latest",state:$s,questions:{a:{type:"noul",instructions:$q}}}' \
    | curl -fsS -m 30 "$URL/v1/systemone" -H 'Content-Type: application/json' -d @- | jq -r '.answers.a.noul';;
*) sed -n '2,8p' "$0"; exit 2;;
esac
