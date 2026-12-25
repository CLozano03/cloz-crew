#!/usr/bin/env bash
# bootstrap.sh: --check reports, install is idempotent, no systemd = warning. Run: bash tests/bootstrap.test.sh
R=$(cd "$(dirname "$0")/.." && pwd); T=$(mktemp -d); trap 'rm -rf "$T"' EXIT; fail=0
ck() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1 ($2 != $3)"; fail=1; fi; }
mkbin() { rm -rf "$1"; mkdir -p "$1"; for t in bash env dirname readlink basename find ln mkdir mv rm cat sed grep git jq date sort uniq tr head; do
  p=$(command -v $t) && ln -s "$p" "$1/$t"; done
  for t in npm node; do printf '#!/bin/sh\nexit 0\n' > "$1/$t"; chmod +x "$1/$t"; done; }
snap() { (cd "$1" && find . -printf '%p %y %l %s\n' | sort; find . -type f -exec cat {} + | cksum); }
mkbin "$T/bin"
# --check with jq missing: names it, installs nothing
mkbin "$T/nojq"; rm "$T/nojq/jq"; mkdir "$T/h0"
out=$(HOME=$T/h0 PATH=$T/nojq "$R/bootstrap.sh" --check 2>&1); rc=$?
ck "check exits non-zero" "$((rc!=0))" 1
ck "check names jq" "$(grep -c 'missing.*jq' <<<"$out")" 1
ck "check installs nothing" "$(ls -A "$T/h0" | wc -l)" 0
# --check with everything present
out=$(HOME=$T/h0 PATH=$T/bin "$R/bootstrap.sh" --check 2>&1); ck "check ok when complete" "$?" 0
ck "check still installs nothing" "$(ls -A "$T/h0" | wc -l)" 0
# full run without systemd: warns, completes; second run changes nothing
mkdir -p "$T/h1/.pi/agent" "$T/h1/.cloz-pi/runtime/node_modules/.bin"
printf '#!/bin/sh\nexit 0\n' > "$T/h1/.cloz-pi/runtime/node_modules/.bin/pi"; chmod +x "$T/h1/.cloz-pi/runtime/node_modules/.bin/pi"
out=$(HOME=$T/h1 PATH=$T/bin "$R/bootstrap.sh" 2>&1); ck "install completes without systemd" "$?" 0
ck "warns about systemd" "$(grep -c 'no user systemd' <<<"$out")" 1
ck "links commands" "$([ -L "$T/h1/.local/bin/cloz-decide" ] && echo y)" y
a=$(snap "$T/h1"); HOME=$T/h1 PATH=$T/bin "$R/bootstrap.sh" >/dev/null 2>&1; ck "second run changes nothing" "$(snap "$T/h1")" "$a"
# failing package install: non-zero exit and a message naming it
mkbin "$T/badnpm"; printf '#!/bin/sh\necho "npm ERR! ERESOLVE" >&2\nexit 1\n' > "$T/badnpm/npm"
mkdir -p "$T/h2/.pi/agent" "$T/h2/.cloz-pi/runtime/node_modules/.bin"; cp "$T/h1/.cloz-pi/runtime/node_modules/.bin/pi" "$T/h2/.cloz-pi/runtime/node_modules/.bin/pi"
out=$(HOME=$T/h2 PATH=$T/badnpm "$R/bootstrap.sh" 2>&1); rc=$?
ck "failed install exits non-zero" "$((rc!=0))" 1
ck "failed install says so" "$(grep -c 'bootstrap: package install failed' <<<"$out")" 1
# pi-vim install must not need a legacy-peer-deps env workaround
ck "pi-vim install passes --legacy-peer-deps itself" "$(grep -c 'legacy-peer-deps.*pi-vim' "$R/bootstrap.sh")" 1
exit $fail
