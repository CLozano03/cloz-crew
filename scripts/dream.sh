#!/usr/bin/env bash
# dream.sh memory | due | collect [days] | spawn [days] | approve|apply <patch> -> out-of-band memory consolidation ("dreaming", docs/DREAMING.md)
#   memory   print the memory dir: outside the repo, one per repo (the same from any of its worktrees)
#   due      exit 0 if no dream ran in the last 12h (spawn stamps $CLOZ_DIR/dream/last); cloz-start prints DREAM DUE from it
#   collect  digest of the last N days (default 7): recurring tool errors from this repo's pi sessions + FAIL/BLOCKED inbox reports
#            -> $CLOZ_DIR/dream/digest.md (counts + evidence session files; never edits anything)
#   spawn    collect, then launch ONE explore worker (skill cloz-dream) that writes a unified diff to $CLOZ_DIR/dream/proposal.patch
#   run      unattended (systemd timer): lock, due, collect, headless pi worker, approve, log. DREAM_FORCE=1 skips the due check
#   approve  puts that patch in the decision inbox as an approval (--preview = the exact diff); answering it `apply` runs `apply` (repo files + memory, both or neither)
#            patch paths: repo files as usual, memory files as agent-memory/<file>
set -euo pipefail
here=$(dirname "$(readlink -f "$0")")
. "$here/lib.sh"
# memory is keyed by the MAIN checkout: a worker worktree (or a cross-project spawn) reads the same one
main=$(git rev-parse --path-format=absolute --git-common-dir); main=${main%/.git}
P="${CLOZ_HOME:-$HOME/.local/state/cloz}/$(basename "$main")-$(printf %s "$main" | cksum | cut -d' ' -f1)"; MEM=$P/agent-memory
mkdir -p "$MEM"; [ -f "$MEM/INDEX.md" ] || printf '# Memory index\n\nOne line per entry: `- [title](file.md): when to read it`.\n' > "$MEM/INDEX.md"
# apply a patch to one side: repo files, or the memory dir (not a repo: the ceiling keeps git from finding one above it)
on_repo() { git -C "$root" apply "$@" --exclude='agent-memory/*'; }
on_memory() { (cd "$P" && GIT_CEILING_DIRECTORIES=$(dirname "$(pwd -P)") git apply "$@" --include='agent-memory/*'); }
check() { local a r n
  [ -s "$p" ] || { echo "empty or missing patch: $p" >&2; exit 1; }
  p=$(realpath "$p")
  ! grep -qE '^(diff --git a/|--- a/|\+\+\+ b/|rename (from|to) |copy (from|to) )memory/' "$p" \
    || { echo "old proposal format, nothing applied: it edits memory/, which left the repo (now agent-memory/ in $P). Reject it and let cloz-dream propose again: $p" >&2; exit 1; }
  on_repo --check "$p" && on_memory --check "$p" || { echo "patch does not apply cleanly: $p" >&2; exit 1; }
  # cap: a patch may not grow AGENTS.md past ${AGENTS_MAX:-40} lines (it must prune to make room)
  read -r a r _ < <(git -C "$root" apply --numstat "$p" | awk '$3=="AGENTS.md"'; echo "0 0")
  n=$(( $(wc -l < "$root/AGENTS.md" 2>/dev/null || echo 0) + a - r ))
  [ "$a" -le "$r" ] || [ "$n" -le "${AGENTS_MAX:-40}" ] || { echo "patch grows AGENTS.md to $n lines (max ${AGENTS_MAX:-40}): prune rules in the same patch" >&2; exit 1; }
}
D="$CLOZ_DIR/dream"; mkdir -p "$D"
cmd=${1:-}; shift || true
collect() { local days=${1:-7} sdir out="$D/digest.md"
  sdir="${PI_CODING_AGENT_DIR:-$HOME/.pi/agent}/sessions/--$(printf %s "${root#/}" | tr / -)--"
  { echo "# Dream digest: $(basename "$root"), last $days days ($(date +%F))"; echo; echo "## Recurring tool errors (count, tool, first line; evidence = session files)"
    : > "$D/batch.txt"; touch "$D/seen.txt"
    [ -d "$sdir" ] && find "$sdir" -name '*.jsonl' -mtime "-$days" | grep -vxFf "$D/seen.txt" > "$D/batch.txt" || true
    if [ -d "$sdir" ]; then
      while read -r f; do
        jq -r --arg f "$(basename "$f")" 'select(.message.isError==true) | [(.message.toolName//"?"), ((.message.content[0].text//"")|split("\n")[0]|.[0:120]), $f] | @tsv' "$f" 2>/dev/null || true
      done < "$D/batch.txt" | awk -F'\t' '{k=$1"\t"$2; n[k]++; if (n[k]<=3) e[k]=e[k]" "$3} END {for (k in n) printf "%d\t%s\t%s\n", n[k], k, e[k]}' | sort -rn | head -30 \
        | awk -F'\t' '{printf "- %s× %s: %s\n  evidence:%s\n", $1,$2,$3,$4}'
    else echo "(no sessions dir $sdir)"; fi
    echo; echo "## Human corrections (heuristic: user messages that start like a correction; confirm in the session file)"
    [ -d "$sdir" ] && while read -r f; do
      jq -r --arg f "$(basename "$f")" 'select(.message.role=="user") | (.message.content|if type=="array" then (.[0].text//"") else (.//"") end|split("\n")[0]) as $t
        | select($t|test("^(no[ ,.!]|no$|don.?t|stop|en vez|mejor |te dije|otra vez|that.s not|wrong|incorrecto|no era|no quiero|no me gusta|eso es|por qu[eé]|why did|revert|deshaz|undo|demasiado|too |fr[aá]gil|sigue sin|still )";"i")) | "- \($t|.[0:120])  (\($f))"' "$f" 2>/dev/null || true
    done < "$D/batch.txt" | head -40
    echo; echo "## Worker reports with STATUS FAIL/BLOCKED"
    grep -lE '^STATUS: *(FAIL|BLOCKED)' "$CLOZ_DIR"/inbox/*.md 2>/dev/null | while read -r r; do echo "- $r: $(grep -m1 -E '^NOTES:' "$r" | cut -c1-200)"; done || true
  } > "$out"; echo "$out"; }
log() { printf '%s\t%s\t%s\n' "$(date +%FT%T)" "$1" "${2:-}" >> "$D/log.tsv"; }
brief() { local d=$1 report=$2 b="$D/brief.md"
  cat > "$b" <<B
Dream over this project's recent work. Use skill cloz-dream.
Digest (read it first): $d
Memory (read first): $MEM/INDEX.md
Write your proposal as ONE unified diff to: $D/proposal.patch
It may change files of this repo (AGENTS.md, skills/, rules/) and memory files; in the diff a memory file $MEM/<file> is agent-memory/<file>.
Facts and preferences go in agent-memory/*.md plus one INDEX.md line each; standing rules go in AGENTS.md/skills. New files are allowed in the diff.
Skip anything already covered: grep AGENTS.md, skills/, rules/, $MEM/ first, and read earlier proposals in $D/patches/ (do not re-propose them).
Every hunk needs evidence from the digest. Do not apply it. $report
B
  echo "$b"; }
case $cmd in
  memory) echo "$MEM" ;;
  due) [ -z "$(find "$D/last" -mmin -720 2>/dev/null)" ] ;;
  collect) collect "${1:-7}" ;;
  spawn) b=$(brief "$(collect "${1:-7}")" "Report per cloz-worker-report with STATUS: DONE and the patch path in EVIDENCE.")
    CLOZ_ANY_TICKET=1 "$here/spawn.sh" explore cloz-dream "dream-$(date +%m%d%H%M)" "$b" && { touch "$D/last"; cat "$D/batch.txt" >> "$D/seen.txt"; } ;; # stamp only after a successful launch
  run) exec 9>"$D/lock"; flock -n 9 || { log busy; exit 0; }
    [ "${DREAM_FORCE:-0}" = 1 ] || "$0" due || exit 0
    d=$(collect "${1:-7}"); h=$(tail -n +2 "$d" | sha256sum | cut -d' ' -f1)
    # incremental: same digest body as the last dream = nothing new to learn
    if [ "${DREAM_FORCE:-0}" != 1 ] && { [ ! -s "$D/batch.txt" ] || [ "$(cat "$D/last.hash" 2>/dev/null)" = "$h" ]; }; then touch "$D/last"; cat "$D/batch.txt" >> "$D/seen.txt"; log unchanged "$d"; exit 0; fi
    # no inbox report: it has no owner, so any open orchestrator would claim it and launch a review; `approve` files the decision
    b=$(brief "$d" "Write NO report file, nothing in $CLOZ_DIR/inbox/: your final message is the report."); rm -f "$D/proposal.patch"
    prof=$("$here/profiles.sh" resolve explore) && eval "$prof"
    # shellcheck disable=SC2086
    # the timer's PATH has no pi: use clozpi's runtime, as cloz-spawn does. A failed run's output is kept, run.out is reused
    ( eval "$("$here/../pi/bin/clozpi" --print-env)"
      ${PI_CMD:-pi} -p --no-session ${p_args:-} --skill "$here/../skills/cloz-dream" "/skill:cloz-dream Read $b and follow it." ) >"$D/run.out" 2>&1 || { f="$D/failed-$(date +%F-%H%M%S).out"; cp "$D/run.out" "$f"; log failed "$f"; exit 1; }
    touch "$D/last"; echo "$h" > "$D/last.hash"; cat "$D/batch.txt" >> "$D/seen.txt"
    if [ -s "$D/proposal.patch" ]; then n="$D/patches/$(date +%F-%H%M).patch"; mkdir -p "$D/patches"; cp "$D/proposal.patch" "$n"
      if "$0" approve "$n" >/dev/null 2>&1; then log pending "$n"; else log rejected "$n"; fi
    else log nothing-repeats "$D/digest.md"; fi ;;
  approve) p=${1:?usage: dream.sh approve <patch>}; check
    "$here/decide.sh" new --from dream --type approval --urgency whenever --title "Dream proposal: apply $(basename "$p")?" \
      --ctx "Out-of-band memory proposal. Answering apply writes it; no command to run. Apply with: cd $root && cloz-dream apply $p" --opt "apply: write it now" --opt "reject: discard" --preview "$p" ;;
  apply) p=${1:?usage: dream.sh apply <patch>}; check; on_memory "$p"; on_repo "$p"; echo "applied: $p" ;;
  *) sed -n 2,11p "$0" | cut -c3-; exit 2 ;;
esac
