#!/usr/bin/env bash
# cloz-finish: the graph is the only engine (graph-engine/11). Run: tests/finish-graph-only.test.sh
. "$(dirname "$0")/finish-graph.setup.sh"
ok "the guide's drawing is the one the code draws" 'diff <(scripts/finish.sh --draw | sed "/^$/d") <(sed -n "/^\`\`\`mermaid$/,/^\`\`\`$/{/^\`\`\`/d;p}" docs/GUIDE.md | sed "/^$/d")'
# work the old engine left in review, with an accept answered and not carried out: named once, never merged on its own
old() (
  W=$T/old; fixture implement; p=$(git -C "$CLOZ_DIR/wt/01-w" rev-parse --show-toplevel)
  git -C "$p" add w.txt; git -C "$p" commit -qm w; sha=$(git -C "$p" rev-parse HEAD)
  mkdir -p "$CLOZ_DIR"/{review,done}; echo "$sha" > "$CLOZ_DIR/review/01-w"; date -r "$CLOZ_DIR/inbox/01-w.md" +%s > "$CLOZ_DIR/done/01-w"
  ver=$(node -e 'const s=require("fs").statSync(process.argv[1],{bigint:true}),d=new Date(Number(s.mtimeNs/1000000n)),p=(n,w=2)=>String(Math.trunc(Math.abs(n))).padStart(w,"0"),o=-d.getTimezoneOffset();console.log(`${d.getFullYear()}-${p(d.getMonth()+1)}-${p(d.getDate())}${p(d.getHours())}:${p(d.getMinutes())}:${p(d.getSeconds())}.${String(s.mtimeNs%1000000000n).padStart(9,"0")}${o<0?"-":"+"}${p(o/60)}${p(o%60)}`)' "$CLOZ_DIR/inbox/01-w.md")
  id=$("$R/scripts/decide.sh" new --from 01-w-review --title t --ctx "Review report: $CLOZ_DIR/inbox/01-w-review.md. Work: $sha $ver;" --opt "fix: f" --opt "accept: a" --rec fix)
  f=$(echo "$CLOZ_HOME"/decisions/$id*.md); mkdir -p "$CLOZ_HOME/decisions/done"
  sed '/^---$/i answer: accept\nanswered_by: human' "$f" > "$CLOZ_HOME/decisions/done/$(basename "$f")"; rm "$f"
  "$R/scripts/finish.sh" --orphans > "$W/1" 2>&1; "$R/scripts/finish.sh" --orphans > "$W/2" 2>&1
  grep -q '^OLD ENGINE WORK: 01-w ' "$W/1" && ! grep -q 'OLD ENGINE' "$W/2" && ! merged && [ -e "$CLOZ_DIR/review/01-w" ] || exit 1
  # the control: the same answer on work of this engine is carried out
  rm "$CLOZ_DIR/oldwork/01-w"; "$R/scripts/finish.sh" --orphans >> "$W/2" 2>&1; merged
)
ok "work in review from the old engine is named, and an old accept does not merge it" old
exit $fail
