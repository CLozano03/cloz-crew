#!/usr/bin/env bash
# bootstrap.sh: --check reports, install is idempotent, no systemd = warning. Run: bash tests/bootstrap.test.sh
unset CLOZ_PUSH_URL CLOZ_PUSH_DESKTOP # never a real alert from a test
R=$(cd "$(dirname "$0")/.." && pwd); T=$(mktemp -d); trap 'rm -rf "$T"' EXIT; fail=0
ck() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1 ($2 != $3)"; fail=1; fi; }
mkbin() { rm -rf "$1"; mkdir -p "$1"; for t in bash env dirname readlink basename find ln mkdir mv rm cat cp mktemp sed grep git jq date sort uniq tr head; do
  p=$(command -v $t) && ln -s "$p" "$1/$t"; done
  for t in npm node python3; do printf '#!/bin/sh\nexit 0\n' > "$1/$t"; chmod +x "$1/$t"; done; }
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
skills() { sed -n 's|^[^#].*/||p' "$R/config/skills.lock" | while read -r n; do mkdir -p "$1/.agents/skills/$n"; done; } # as if already downloaded
no_net() { printf '[url "file:///nonexistent/"]\n\tinsteadOf = https://github.com/\n' > "$1/.gitconfig"; }
mkdir -p "$T/h1/.pi/agent" "$T/h1/.cloz-pi/runtime/node_modules/.bin"
printf '#!/bin/sh\nexit 0\n' > "$T/h1/.cloz-pi/runtime/node_modules/.bin/pi"; chmod +x "$T/h1/.cloz-pi/runtime/node_modules/.bin/pi"
skills "$T/h1"; no_net "$T/h1"
out=$(HOME=$T/h1 PATH=$T/bin "$R/bootstrap.sh" 2>&1); ck "install completes without systemd" "$?" 0
ck "warns about systemd" "$(grep -c 'no user systemd' <<<"$out")" 1
ck "links commands" "$([ -L "$T/h1/.local/bin/cloz-decide" ] && echo y)" y
a=$(snap "$T/h1"); HOME=$T/h1 PATH=$T/bin "$R/bootstrap.sh" >/dev/null 2>&1; ck "second run changes nothing" "$(snap "$T/h1")" "$a"
# upgrade: a link to a script that no longer exists is dropped, whatever the clone's directory is called
ln -s "$R/scripts/gone.sh" "$T/h1/.local/bin/cloz-gone"
HOME=$T/h1 PATH=$T/bin "$R/bootstrap.sh" >/dev/null 2>&1; ck "upgrade with a removed command succeeds" "$?" 0
ck "removed command's link is dropped" "$([ -L "$T/h1/.local/bin/cloz-gone" ] && echo y)" ""
ln -s "$R/pi/bin/clozpi" "$T/h1/.local/bin/pi"; HOME=$T/h1 PATH=$T/bin "$R/bootstrap.sh" >/dev/null 2>&1; ck "the user's pi link to clozpi is kept" "$([ -L "$T/h1/.local/bin/pi" ] && echo y)" y; rm -f "$T/h1/.local/bin/pi"
# budget.conf: created when missing, and the gates then pass on a HOME with no session logs
B=$T/h1/.config/cloz/budget.conf
ck "install creates budget.conf with the defaults" "$(. "$B" 2>/dev/null; echo "$LIMIT $BLOCK_PCT $BLOCK_PCT_7D $MAX_SPAWN_HOUR $MAX_SPAWN_DAY $MAX_CONCURRENT")" "0 90 95 8 60 4"
gate() { env -u PI_CODING_AGENT_DIR -u BLOCK_PCT -u BLOCK_PCT_7D HOME="$T/h1" CLOZ_HOME="$T/state" "$R/scripts/$1.sh" "${@:2}" 2>&1; }
out=$(gate budget --check); ck "budget check passes after install ($out)" "$?" 0
out=$(gate quota check); ck "quota check passes after install ($out)" "$?" 0
# an existing file is never changed
echo 'LIMIT=5' > "$B"; HOME=$T/h1 PATH=$T/bin "$R/bootstrap.sh" >/dev/null 2>&1; ck "existing budget.conf is kept" "$(cat "$B")" 'LIMIT=5'
# a machine that still has the old local model is told how to remove it; nothing is deleted
ck "no removal notice on a clean machine" "$(grep -c jevos <<<"$out")" 0
mkdir -p "$T/h1/.local/share/jevos" "$T/h1/.config/systemd/user"; ln -s /gone "$T/h1/.config/systemd/user/jevos.service"
out=$(HOME=$T/h1 PATH=$T/bin "$R/bootstrap.sh" 2>&1)
ck "prints the removal commands" "$(grep -c -e 'systemctl --user stop jevos' -e "rm -rf .*$T/h1/.local/share/jevos" <<<"$out")" 2
ck "deletes nothing" "$([ -L "$T/h1/.config/systemd/user/jevos.service" ] && [ -d "$T/h1/.local/share/jevos" ] && echo y)" y
# third-party skills: a missing one that cannot be downloaded stops the install and names its repo
rm -r "$T/h1/.agents/skills/tdd"; out=$(HOME=$T/h1 PATH=$T/bin "$R/bootstrap.sh" 2>&1); rc=$?
ck "missing skill without network stops the install" "$((rc!=0)) $(grep -c 'install failed.*mattpocock/skills' <<<"$out")" "1 1"
ck "every skill of the profiles and clozpi is ours, ponytail's or in the lock" "$({ grep -v '^#' "$R/pi/config/skills-core.txt"; sed -n 's/^SKILLS="\(.*\)"/\1/p' "$R"/profiles/*.conf | tr ' ' '\n'; } | sort -u | while read -r n; do
  [ "$n" = ponytail ] || [ -d "$R/skills/$n" ] || grep -q "/$n\$" "$R/config/skills.lock" || echo "$n"; done)" ""
# old Node
mkbin "$T/oldnode"; printf '#!/bin/sh\n[ "$1" = --version ] && echo v20.0.0\nexit 1\n' > "$T/oldnode/node"
ck "old Node refused" "$(HOME=$T/h0 PATH=$T/oldnode "$R/bootstrap.sh" --check 2>&1 | grep -c 'Node 22.18.*v20.0.0')" 1
# failing package install: non-zero exit and a message naming it
mkbin "$T/badnpm"; printf '#!/bin/sh\necho "npm ERR! ERESOLVE" >&2\nexit 1\n' > "$T/badnpm/npm"
mkdir -p "$T/h2/.pi/agent" "$T/h2/.cloz-pi/runtime/node_modules/.bin"; cp "$T/h1/.cloz-pi/runtime/node_modules/.bin/pi" "$T/h2/.cloz-pi/runtime/node_modules/.bin/pi"
skills "$T/h2"; no_net "$T/h2"
out=$(HOME=$T/h2 PATH=$T/badnpm "$R/bootstrap.sh" 2>&1); rc=$?
ck "failed install exits non-zero" "$((rc!=0))" 1
ck "failed install says so" "$(grep -c 'bootstrap: package install failed' <<<"$out")" 1
# pi-vim install must not need a legacy-peer-deps env workaround
ck "pi-vim install passes --legacy-peer-deps itself" "$(grep -c 'legacy-peer-deps.*pi-vim' "$R/bootstrap.sh")" 1
exit $fail
