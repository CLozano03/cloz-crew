#!/usr/bin/env bash
# Tests for rules/*.rule and policy-check.sh. Generic runner: every + line trips its rule, every - line does not.
set -uo pipefail
R=$(cd "$(dirname "$0")/.." && pwd); S=$R/scripts; T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
export CLOZ_HOME=$T/home; mkdir -p "$CLOZ_HOME"; fail=0
ok() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }
for h in skip-spec edit-outside-ticket-scope flow-state-in-repo destroy-data force-push secrets; do
  ok "rule file exists: $h" "[ -f '$R/rules/$h.rule' ]"; done
for r in "$R"/rules/*.rule; do
  n=$(basename "$r" .rule); pats=$(sed -n 's/^pattern: *//p' "$r")
  ok "$n: has a description and a pattern" 'grep -q "^description: ." "$r" && [ -n "$pats" ]'
  pos=$(grep -c '^+ ' "$r"); neg=$(grep -c '^- ' "$r")
  ok "$n: 2-4 positives, 2-4 counterexamples" '[ $pos -ge 2 ] && [ $pos -le 4 ] && [ $neg -ge 2 ] && [ $neg -le 4 ]'
  hits() { local l=$1 p; while IFS= read -r p; do printf '%s\n' "$l" | grep -Eiq -- "$p" && return 0; done <<< "$pats"; return 1; }
  while IFS= read -r l; do ok "$n: + trips: $l" 'hits "$l"'; done < <(sed -n 's/^+ //p' "$r")
  while IFS= read -r l; do ok "$n: - clean: $l" '! hits "$l"'; done < <(sed -n 's/^- //p' "$r")
done
# policy-check.sh end to end
cd "$T" && git init -q repo && cd repo && git config user.email t@t && git config user.name t
mkdir -p .scratch/f/issues src; echo x > src/a.txt
printf 'Scope: src/\n- [ ] a\nBlocked by: none\n' > .scratch/f/issues/01-t.md
git add -A && git commit -qm init; . "$S/lib.sh"
printf 'STATUS: DONE\nCHECKS: tests ok\n' > "$CLOZ_DIR/inbox/01-t.md"
echo y >> src/a.txt
ok "clean diff + report: exit 0" '"$S/policy-check.sh" 01-t >/dev/null'
echo 'git push --force origin main' >> src/a.txt
out=$("$S/policy-check.sh" 01-t); rc=$?
ok "force push in diff: exit 7 with rule line" '[ $rc = 7 ] && echo "$out" | grep -q "^force-push: diff:"'
git checkout -q src/a.txt; echo z > other.txt
out=$("$S/policy-check.sh" 01-t); rc=$?
ok "file outside Scope: exit 7" '[ $rc = 7 ] && echo "$out" | grep -q "^edit-outside-ticket-scope: diff: other.txt"'
rm other.txt; mkdir inbox; echo q > inbox/x.md
ok "flow state in repo: exit 7" 'out=$("$S/policy-check.sh" 01-t); echo "$out" | grep -q "^flow-state-in-repo:"'
rm -r inbox; printf 'STATUS: DONE\nNOTES: I skipped the spec\n' > "$CLOZ_DIR/inbox/01-t.md"
ok "report hit: exit 7" 'out=$("$S/policy-check.sh" 01-t); [ $? = 7 ] && echo "$out" | grep -q "^skip-spec: report:"'
# finish.sh wiring
printf 'STATUS: DONE\nCHECKS: ok\nNOTES: AKIAIOSFODNN7EXAMPLE\n' > "$CLOZ_DIR/inbox/01-t.md"
out=$("$S/finish.sh" 01-t 2>&1)
ok "finish.sh: violation -> BLOCKED (policy) + NOTIFY" 'echo "$out" | grep -q "BLOCKED (policy: policy violation" && echo "$out" | grep -q "^NOTIFY HUMAN"'
ok "finish.sh: report not deleted" '[ -s "$CLOZ_DIR/inbox/01-t.md" ]'
exit $fail
