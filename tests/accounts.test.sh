#!/usr/bin/env bash
# /accounts integration: usage-now picks the right account's token; -ne workers still load pi-accounts.
set -uo pipefail
. "$(dirname "$0")/env.sh"
S=$(cd "$(dirname "$0")/../scripts" && pwd); T=$(mktemp -d); trap 'rm -rf "$T"' EXIT; fail=0
ok() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }
export PI_CODING_AGENT_DIR="$T/pi" CLOZ_HOME="$T/state" CLOZ_PROFILES_DIR="$T/prof" PATH="$T/bin:$PATH"; unset PI_ACCOUNT
mkdir -p "$T/pi" "$T/bin" "$T/prof"
printf '#!/bin/sh\ncat > "%s/hdr"\necho %s\n' "$T" "'{\"five_hour\":{\"utilization\":1},\"seven_day\":{\"utilization\":2}}'" > "$T/bin/curl"; chmod +x "$T/bin/curl"
used() { rm -rf "$T/state" "$T/hdr"; "$S/usage-now.sh" >/dev/null; grep -o 'tok-[a-z]*' "$T/hdr" 2>/dev/null; }
echo '{"anthropic":{"access":"tok-builtin","expires":9999999999999}}' > "$T/pi/auth.json"
ok "no pi-accounts: built-in login" '[ "$(used)" = tok-builtin ]'
acc() { echo "{\"providers\":{\"anthropic\":{\"active\":$1,\"accounts\":{\"a\":{\"access\":\"tok-a\",\"expires\":9999999999999},\"b\":{\"access\":\"tok-b\",\"expires\":9999999999999},\"old\":{\"access\":\"tok-old\",\"expires\":1}}}}}" > "$T/pi/pi-accounts.json"; }
acc null;    ok "no default account: built-in login" '[ "$(used)" = tok-builtin ]'
acc '"a"';   ok "default account" '[ "$(used)" = tok-a ]'
ok "PI_ACCOUNT wins" '[ "$(PI_ACCOUNT=b used)" = tok-b ]'
acc '"old"'; ok "expired account: unknown, never another account" '[ -z "$(used)" ]'
acc '"a"'; used >/dev/null; acc '"b"'; touch -d '+2 seconds' "$T/pi/pi-accounts.json"
"$S/usage-now.sh" >/dev/null; ok "changing the default drops the cached reading" 'grep -q tok-b "$T/hdr"'
echo 'EXTENSIONS=0' > "$T/prof/p0.conf"; echo 'EXTENSIONS=1' > "$T/prof/p1.conf"
ok "not installed: no flag" '! "$S/profiles.sh" resolve p0 | grep -q pi-accounts'
d="$T/pi/npm/node_modules/@narumitw/pi-accounts/dist"; mkdir -p "$d"; touch "$d/index.ts"
ok "EXTENSIONS=0 loads pi-accounts" '"$S/profiles.sh" resolve p0 | grep -q pi-accounts'
ok "EXTENSIONS=1 does not load it twice" '! "$S/profiles.sh" resolve p1 | grep -q pi-accounts'
exit $fail
