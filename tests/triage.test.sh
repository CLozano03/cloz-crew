#!/usr/bin/env bash
# Tests: triage profile + per-project decision filtering. Run: tests/triage.test.sh
set -uo pipefail
. "$(dirname "$0")/env.sh"
R=$(cd "$(dirname "$0")/.." && pwd); S=$R/scripts; T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
export CLOZ_HOME=$T/home CLOZ_PROFILES_DIR=$T/none; mkdir -p "$CLOZ_HOME"; fail=0
ok() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }
ok "triage profile listed" 'o=$("$S/profiles.sh" list); echo "$o" | grep -q "^triage "'
ok "triage profile resolves" '"$S/profiles.sh" resolve triage >/dev/null'
ok "triage cannot write/edit" '! grep -E "^TOOLS=.*(write|edit)" "$R/profiles/triage.conf"'
cd "$T" && git init -q mine && cd mine
a=$("$S/decide.sh" new --from w --title "mine-q" --opt "A: x" --opt "B: y")
b=$("$S/decide.sh" new --from w --title "other-q" --project zitadel-poc --opt "A: x" --opt "B: y")
ok "new defaults project to repo name" 'grep -q "^project: mine$" "$CLOZ_HOME/decisions/$a.md"'
ok "pending hides other projects" 'o=$("$S/decide.sh" pending); echo "$o" | grep -q mine-q && ! echo "$o" | grep -q other-q'
ok "list hides other projects" 'o=$("$S/decide.sh" list); echo "$o" | grep -q mine-q && ! echo "$o" | grep -q other-q'
ok "pending --project X shows X only" 'o=$("$S/decide.sh" pending --project zitadel-poc); echo "$o" | grep -q other-q && ! echo "$o" | grep -q mine-q'
ok "pending --json hides other projects" '! "$S/decide.sh" pending --json | grep -q other-q'
ok "--project all shows both" 'o=$("$S/decide.sh" list --project all); echo "$o" | grep -q mine-q && echo "$o" | grep -q other-q'
# triage never closes/approves: reading + listing leaves decisions open
"$S/decide.sh" list >/dev/null; "$S/decide.sh" pending --json >/dev/null
ok "triage commands leave decisions open" '[ -f "$CLOZ_HOME/decisions/$a.md" ] && grep -q "^status: open" "$CLOZ_HOME/decisions/$a.md"'
# triage act/ignore step: score + mark, never close
m=$(CLOZ_JEVOS_CMD=/bin/true "$S/decide.sh" new --from w --title "mark-q" --opt "A: x" --opt "B: y")
"$S/decide.sh" mark "$m" ignore >/dev/null
ok "mark ignore tags, stays open" 'grep -q "^escalation: ignore" "$CLOZ_HOME/decisions/$m.md" && grep -q "^status: open" "$CLOZ_HOME/decisions/$m.md"'
"$S/decide.sh" mark "$m" act >/dev/null
ok "mark keeps first escalation" '[ "$(grep -c "^escalation:" "$CLOZ_HOME/decisions/$m.md")" = 1 ]'
ok "mark rejects other values (no approve/close)" '! "$S/decide.sh" mark "$m" approve 2>/dev/null; [ -f "$CLOZ_HOME/decisions/$m.md" ]'
ok "triage profile/docs forbid answer" 'grep -qi "never closes or approves" "$R/profiles/triage.conf"'
exit $fail
