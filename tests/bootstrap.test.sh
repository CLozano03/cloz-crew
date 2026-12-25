#!/usr/bin/env bash
# bootstrap.sh: --check reports, install is idempotent, no systemd = warning. Run: bash tests/bootstrap.test.sh
R=$(cd "$(dirname "$0")/.." && pwd); T=$(mktemp -d); trap 'rm -rf "$T"' EXIT; fail=0
ck() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1 ($2 != $3)"; fail=1; fi; }
mkbin() { rm -rf "$1"; mkdir -p "$1"; for t in bash env dirname readlink basename find ln mkdir mv rm cp cat sed grep git jq date sort uniq tr head; do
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
# budget.conf: created when missing, and the gates then pass on a HOME with no session logs
B=$T/h1/.config/cloz/budget.conf
ck "install creates budget.conf with the defaults" "$(. "$B" 2>/dev/null; echo "$LIMIT $BLOCK_PCT $BLOCK_PCT_7D $MAX_SPAWN_HOUR $MAX_SPAWN_DAY $MAX_CONCURRENT")" "0 90 95 8 60 4"
gate() { env -u PI_CODING_AGENT_DIR -u BLOCK_PCT -u BLOCK_PCT_7D HOME="$T/h1" CLOZ_HOME="$T/state" "$R/scripts/$1.sh" "${@:2}" 2>&1; }
out=$(gate budget --check); ck "budget check passes after install ($out)" "$?" 0
out=$(gate quota check); ck "quota check passes after install ($out)" "$?" 0
# an existing file is never changed
echo 'LIMIT=5' > "$B"; HOME=$T/h1 PATH=$T/bin "$R/bootstrap.sh" >/dev/null 2>&1; ck "existing budget.conf is kept" "$(cat "$B")" 'LIMIT=5'
exit $fail
