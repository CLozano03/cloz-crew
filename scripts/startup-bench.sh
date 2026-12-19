#!/usr/bin/env bash
# startup-bench.sh <profile> [runs=3] -> times a real worker's startup (pane creation -> agent idle) per configuration, prints the median
# and writes docs/startup-bench-<profile>-<date>.md. Configurations: full profile, -ne, and the profile without each -e flag (package/extension).
# No prompt is ever sent, so there is no model call. Needs herdr (run inside it), pi and the clock: run by hand, no automated test.
set -euo pipefail
here=$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd)
prof=${1:?usage: cloz-startup-bench <profile> [runs]} runs=${2:-3}
[ "${HERDR_ENV:-}" = 1 ] || { echo "not inside herdr" >&2; exit 1; }
eval "$("$here/scripts/profiles.sh" resolve "$prof")"
root=$(git -C "$here" rev-parse --show-toplevel); [ "$p_kind" = pi ] || { echo "only pi profiles" >&2; exit 2; }
read -ra toks <<< "$p_args"
# variants: label|args. Skills are not loaded (they are small and by path); everything else is the real profile's flags.
declare -a labels=("full profile") cfgs=("$p_args")
case " $p_args " in *" -ne "*) ;; *) labels+=("-ne (no discovered extensions)"); cfgs+=("-ne $p_args");; esac
for ((i=0;i<${#toks[@]};i++)); do
  [ "${toks[i]}" = -e ] || continue; e=${toks[i+1]}; rest=("${toks[@]:0:i}" "${toks[@]:i+2}")
  labels+=("without $(basename "$(dirname "$(dirname "$e")")")/$(basename "$e")"); cfgs+=("${rest[*]}")
done
median() { printf '%s\n' "$@" | sort -n | awk '{a[NR]=$1} END{print a[int((NR+1)/2)]}'; }
run1() { # args -> ms until idle
  local t0 pane name="bench$$x$RANDOM"; t0=$(date +%s%N)
  pane=$("$here/scripts/place.sh" "$root" "bench-$prof")
  herdr pane run "$pane" "export CLOZ_WORKER=1 CLOZ_DIR=$(mktemp -d) CLOZ_WORKER_ID=$name; "'eval "$(clozpi --print-env)"' >/dev/null; sleep 1
  # shellcheck disable=SC2086
  herdr agent start "$name" --kind pi --pane "$pane" -- $1 >/dev/null 2>&1 || true
  herdr agent wait "$name" --until idle --timeout 60000 >/dev/null || { herdr pane close "$pane" >/dev/null 2>&1; echo "no idle in 60s" >&2; return 1; }
  echo $(( ($(date +%s%N) - t0) / 1000000 )); herdr pane close "$pane" >/dev/null 2>&1
}
out="$here/docs/startup-bench-$prof-$(date +%F).md"; ver=$(pi --version 2>&1 | tail -1); base=""; min=""
{ echo "# Startup bench: $prof"; echo; echo "Date: $(date -Is). pi version: $ver. Runs per configuration: $runs (median). Measured from pane creation to idle; no prompt sent."; echo
  echo "| configuration | median ms | runs ms | delta vs full |"; echo "|---|---|---|---|"; } > "$out"
for i in "${!cfgs[@]}"; do
  ms=(); for ((r=0;r<runs;r++)); do ms+=("$(run1 "${cfgs[i]}")"); done
  m=$(median "${ms[@]}"); [ -n "$base" ] || base=$m; { [ -z "$min" ] || [ "$m" -lt "$min" ]; } && min=$m
  echo "${labels[i]}: median ${m} ms (${ms[*]})"
  echo "| ${labels[i]} | $m | ${ms[*]} | $((m - base)) |" >> "$out"
done
t=$(( (min * 125 / 100 + 99) / 100 * 100 ))
{ echo; echo "Cost of a component = full profile minus the row without it (negative delta = removing it saves time; noise is about the spread of the runs)."
  echo; echo "Proposed threshold: a worker is ready in <= ${t} ms (leanest configuration ${min} ms + 25%). Trim any component whose removal saves more than 10% of full (${base} ms) and the worker does not need."; } >> "$out"
echo "report: $out"
