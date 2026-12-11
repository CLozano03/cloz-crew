#!/usr/bin/env bash
# tidy-check.sh: counts from git, model stubbed via PATH. Run: bash tests/tidy-check.test.sh
S=$(cd "$(dirname "$0")/../scripts" && pwd); T=$(mktemp -d); trap 'rm -rf "$T"' EXIT; fail=0
ck() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1 ($2 != $3)"; fail=1; fi; }
export CLOZ_HOME=$T/home; unset CLOZ_ORCH_DIR; mkdir "$T/bin"; printf '#!/bin/sh\necho "${STUB_P:-0.9}"\n' > "$T/bin/cloz-jevos"; chmod +x "$T/bin/cloz-jevos"; export PATH="$T/bin:$PATH"
cd "$T" && git init -q -b main r && cd r && git -c user.email=a@b -c user.name=a commit -q --allow-empty -m i
git branch old; echo x > a; echo y > b
o=$("$S/tidy-check.sh"); case "$o" in *"SUGGESTED"*"2 dirty, 1 merged"*) r=ok;; *) r="$o";; esac; ck "high score suggests, counts from git" "$r" ok
o=$(STUB_P=0.2 "$S/tidy-check.sh"); case "$o" in *" ok "*) r=ok;; *) r="$o";; esac; ck "low score does not suggest" "$r" ok
o=$(cd "$T" && "$S/tidy-check.sh"); ck "not a repo is harmless" "$o" "tidy-check: not a git repo"
printf '#!/bin/sh\nexit 1\n' > "$T/bin/cloz-jevos"; o=$("$S/tidy-check.sh"); case "$o" in *"model unavailable"*) r=ok;; *) r="$o";; esac; ck "model down falls back to counts" "$r" ok
printf '#!/bin/sh\necho "${STUB_P:-0.9}"\n' > "$T/bin/cloz-jevos"
case "$("$S/tidy-check.sh" 2>&1)" in *"NOTIFY HUMAN: Lanzamos tidy"*) r=ok;; *) r=no;; esac; ck "SUGGESTED prints the ask payload" "$r" ok
case "$(STUB_P=0.2 "$S/tidy-check.sh" 2>&1)" in *"NOTIFY HUMAN"*) r=no;; *) r=ok;; esac; ck "no payload when not suggested" "$r" ok
exit $fail
