# Sourced by the finish-graph*.test.sh parts (graph-engine/17): their common environment and fixtures. Each part ends with: exit $fail
. "$(dirname "$0")/env.sh"
cd "$(dirname "$0")/.." || exit 1
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT; fail=0
# the caller's cloz state is never reached, not even by a line that runs before fixture
export HOME=$T CLOZ_HOME=$T/home CLOZ_DIR=$T/home/state CLOZ_ORCH_DIR=$T/home/state
ok() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }
R=$PWD
# one repo with ticket 01-w in two features, its work done in feature b: $1 = profile. Leaves the shell in the repo.
fixture() {
  export HOME=$W CLOZ_HOME=$W/home CLOZ_DIR=$W/home/state CLOZ_ORCH_DIR=$W/home/state CLOZ_JEVOS_CMD=/bin/true CLOZ_SPAWN_CMD=/bin/true CLOZ_TEST_ENGINE=graph
  export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t PATH="$W/bin:$PATH"
  mkdir -p "$W/bin" "$CLOZ_DIR"/{inbox,meta} "$W"/repo/.scratch/{a,b}/issues; printf '#!/bin/sh\nexit 1\n' > "$W/bin/herdr"; chmod +x "$W/bin/herdr"
  cd "$W/repo" && git init -qb develop && echo a > a && git add a && git commit -qm i || exit 1
  for f in a b; do touch .scratch/$f/spec.md; printf 'spec\ntickets\n' > .scratch/$f/.approved; printf '# 01\n**Blocked by:** None\n- [ ] x\n' > .scratch/$f/issues/01-w.md; done
  echo "{\"profile\":\"$1\",\"skill\":\"cloz-implement\"}" > "$CLOZ_DIR/meta/01-w.json"
  p=$("$R/scripts/wt.sh" new b 01-w | tail -1); echo w > "$p/w.txt"; report 01-w DONE
}
report() { printf 'STATUS: %s\nCHECKS: x\n' "$2" > "$CLOZ_DIR/inbox/$1.md"; }
merged() { git cat-file -e feat/b:w.txt 2>/dev/null; }
# questions filed so far
asked() { ls "$CLOZ_DIR/../decisions" 2>/dev/null | grep -c '\.md$'; }
# every operation, 16 at a time, until finish is not killed any more: $@ = the cut and its first argument
sweep() {
  local k=1 done_= pids p
  while [ -z "$done_" ] && [ $k -lt 200 ]; do
    pids=(); for _ in $(seq 16); do "$@" $k & pids+=($!); k=$((k+1)); done
    for p in "${pids[@]}"; do wait "$p" && done_=1; done
  done
  [ $k -gt ${MIN:-17} ] # more than one batch was killed: the injector works
}
