# Shared jevos scoring. jevos_score INPUT QUESTION -> prints a numeric score, or nothing (jevos down / bad output). Never fails.
# CLOZ_JEVOS_CMD overrides jevos.sh (tests).
jevos_score() {
  local sc here; here=$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/..
  sc=$("${CLOZ_JEVOS_CMD:-$here/jevos.sh}" ask "$1" "$2" 2>/dev/null) || sc=
  case $sc in ''|*[!0-9.]*|*.*.*) sc=;; esac
  printf %s "$sc"; return 0; }
