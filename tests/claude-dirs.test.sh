#!/usr/bin/env bash
# Tests for cloz-claude-dirs (scripts/claude-dirs.sh). Fake $HOME. Run: tests/claude-dirs.test.sh
unset CLOZ_PUSH_URL CLOZ_PUSH_DESKTOP # never a real alert from a test
set -uo pipefail
S=$(cd "$(dirname "$0")/../scripts" && pwd); T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
export HOME=$T/h; mkdir -p "$HOME/repoA/.git" "$HOME/repoB/.git" "$HOME/plain" "$HOME/work" "$HOME/.config/cloz"; fail=0
echo '["~/work"]' > "$HOME/.config/cloz/claude-dirs.json"
ok() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }
f=$T/settings.json; echo '{"permissions":{"additionalDirectories":["/keep"],"allow":["x"]}}' > "$f"
"$S/claude-dirs.sh" "$f"; has() { jq -e --arg d "$1" '.permissions.additionalDirectories|index($d)' "$f" >/dev/null; }
ok "git repos in ~ allowed"          'has "$HOME/repoA" && has "$HOME/repoB"'
ok "configured dirs allowed (~ expanded)" 'has /tmp && has "$HOME/.local/state/cloz"'
ok "own local list added"            'has "$HOME/work"'
ok "non-repo dir under ~ still asks" '! has "$HOME/plain"'
ok "outside ~ still asks"            '! has /etc && ! has "$HOME"'
ok "existing entries and rules kept" 'has /keep && [ "$(jq -r ".permissions.allow[0]" "$f")" = x ]'
a=$(jq -S . "$f"); "$S/claude-dirs.sh" "$f"
ok "idempotent"                      '[ "$a" = "$(jq -S . "$f")" ]'
rm -f "$f"; "$S/claude-dirs.sh" "$f"
ok "creates missing settings"        'has "$HOME/repoA"'
exit $fail
