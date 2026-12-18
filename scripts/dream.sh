#!/usr/bin/env bash
# dream.sh due | collect [days] | spawn [days] | approve <patch> -> out-of-band memory consolidation ("dreaming", docs/explore/dreaming-memoria-agentes.md)
#   due      exit 0 if no dream ran in the last 24h (spawn stamps $CLOZ_DIR/dream/last); cloz-start prints DREAM DUE from it
#   collect  digest of the last N days (default 7): recurring tool errors from this repo's pi sessions + FAIL/BLOCKED inbox reports
#            -> $CLOZ_DIR/dream/digest.md (counts + evidence session files; never edits anything)
#   spawn    collect, then launch ONE explore worker (skill cloz-dream) that writes a unified diff to $CLOZ_DIR/dream/proposal.patch
#   approve  puts that patch in the decision inbox as an approval (--preview = the exact diff); applying it (git apply) is a human-approved step
set -euo pipefail
here=$(dirname "$(readlink -f "$0")")
. "$here/lib.sh"
D="$CLOZ_DIR/dream"; mkdir -p "$D"
cmd=${1:-}; shift || true
collect() { local days=${1:-7} sdir out="$D/digest.md"
  sdir="${PI_CODING_AGENT_DIR:-$HOME/.pi/agent}/sessions/--$(printf %s "${root#/}" | tr / -)--"
  { echo "# Dream digest: $(basename "$root"), last $days days ($(date +%F))"; echo; echo "## Recurring tool errors (count, tool, first line; evidence = session files)"
    if [ -d "$sdir" ]; then
      find "$sdir" -name '*.jsonl' -mtime "-$days" | while read -r f; do
        jq -r --arg f "$(basename "$f")" 'select(.message.isError==true) | [(.message.toolName//"?"), ((.message.content[0].text//"")|split("\n")[0]|.[0:120]), $f] | @tsv' "$f" 2>/dev/null || true
      done | awk -F'\t' '{k=$1"\t"$2; n[k]++; if (n[k]<=3) e[k]=e[k]" "$3} END {for (k in n) printf "%d\t%s\t%s\n", n[k], k, e[k]}' | sort -rn | head -30 \
        | awk -F'\t' '{printf "- %s× %s: %s\n  evidence:%s\n", $1,$2,$3,$4}'
    else echo "(no sessions dir $sdir)"; fi
    echo; echo "## Worker reports with STATUS FAIL/BLOCKED"
    grep -lE '^STATUS: *(FAIL|BLOCKED)' "$CLOZ_DIR"/inbox/*.md 2>/dev/null | while read -r r; do echo "- $r: $(grep -m1 -E '^NOTES:' "$r" | cut -c1-200)"; done || true
  } > "$out"; echo "$out"; }
case $cmd in
  due) [ -z "$(find "$D/last" -mmin -1440 2>/dev/null)" ] ;;
  collect) collect "${1:-7}" ;;
  spawn) d=$(collect "${1:-7}"); b="$D/brief.md"
    cat > "$b" <<B
Dream over this project's recent work. Use skill cloz-dream.
Digest (read it first): $d
Write your proposal as a unified diff against files of this repo (AGENTS.md, skills/, rules/) to: $D/proposal.patch
Every hunk needs evidence from the digest. Do not apply it. Report with STATUS: DONE and the patch path in EVIDENCE.
B
    touch "$D/last"
    CLOZ_ANY_TICKET=1 exec "$here/spawn.sh" explore cloz-dream "dream-$(date +%m%d%H%M)" "$b" ;;
  approve) p=${1:?usage: dream.sh approve <patch>}; [ -s "$p" ] || { echo "empty or missing patch: $p" >&2; exit 1; }
    git -C "$root" apply --check "$p" || { echo "patch does not apply cleanly: $p" >&2; exit 1; }
    "$here/decide.sh" new --from dream --type approval --urgency whenever --title "Dream proposal: apply $(basename "$p")?" \
      --ctx "Out-of-band memory proposal. Apply with: git -C $root apply $p" --opt "apply: git apply it" --opt "reject: discard" --preview "$p" ;;
  *) sed -n 2,6p "$0" | cut -c3-; exit 2 ;;
esac
