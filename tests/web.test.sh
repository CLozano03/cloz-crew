#!/usr/bin/env bash
# Tests for cloz-web (scripts/web.sh): /state.json over a temp CLOZ_HOME. Run: tests/web.test.sh
unset CLOZ_PUSH_URL CLOZ_PUSH_DESKTOP # never a real alert from a test
set -uo pipefail
S=$(cd "$(dirname "$0")/../scripts" && pwd); T=$(mktemp -d); fail=0
export CLOZ_HOME=$T/home; P=$((20000 + RANDOM % 20000)); export CLOZ_WEB_PORT=$P
trap 'kill $pid 2>/dev/null; chmod -R u+rwx "$T"; rm -rf "$T"' EXIT
ok() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }
a=$CLOZ_HOME/alpha-1; b=$CLOZ_HOME/beta-2; mkdir -p "$a/inbox" "$a/log" "$a/panes" "$a/agents" "$b/inbox" "$CLOZ_HOME/noinbox/log" "$CLOZ_HOME/bad-3/inbox"
echo p > "$a/panes/w1"; printf '10:00 EMPIEZO add login\n10:05 SIGO tests green\n' > "$a/log/w1.log"
printf 'STATUS: DONE\n' > "$a/inbox/w2.md"; printf 'STATUS: FAIL\n' > "$b/inbox/w3.md"
echo x > "$a/agents/w4"
echo y > "$CLOZ_HOME/bad-3/inbox/w9.md"; chmod 000 "$CLOZ_HOME/bad-3/inbox/w9.md"   # unreadable report = failing source
# waiting states + a project that is no git repo and has no issues dir (CLOZ_HOME dirs never are)
echo p > "$a/panes/w5"; echo p > "$a/panes/w6"; echo p > "$a/panes/w7"
jq -cn '{from:"w5",to:"human",status:"pending"}' >> "$a/messages.jsonl"; jq -cn '{from:"w6",to:"other",status:"pending"}' >> "$a/messages.jsonl"
mkdir -p "$CLOZ_HOME/decisions"; printf 'status: open\nfrom: w7\nurgency: now\ntype: decision\ntitle: Q\nproject: none\n---\n' > "$CLOZ_HOME/decisions/d1.md"
printf 'status: open\nfrom: w8\nurgency: now\ntype: decision\ntitle: Mine\nproject: alpha\n---\n' > "$CLOZ_HOME/decisions/d2.md"
printf 'status: open\nfrom: w9\nurgency: now\ntype: decision\ntitle: Other\nproject: beta\n---\n' > "$CLOZ_HOME/decisions/d3.md"
"$S/web.sh" & pid=$!
for _ in $(seq 50); do curl -sf "localhost:$P/state.json" >/dev/null 2>&1 && break; sleep 0.1; done
j=$(curl -s "localhost:$P/state.json")
ok "valid JSON"                          'echo "$j" | jq -e . >/dev/null'
ok "lists projects with inbox only"      '[ "$(echo "$j" | jq -c "[.projects|keys[]]|sort")" = "[\"alpha-1\",\"bad-3\",\"beta-2\"]" ]'
ok "working agent: state, intent, last"  'echo "$j" | jq -e ".projects[\"alpha-1\"].agents[]|select(.id==\"w1\")|.state==\"trabajando\" and .intent==\"add login\" and .last==\"tests green\"" >/dev/null'
ok "report DONE = listo-para-revisar"    'echo "$j" | jq -e ".projects[\"alpha-1\"].agents[]|select(.id==\"w2\")|.state==\"listo-para-revisar\"" >/dev/null'
ok "agents record only = muerto"         'echo "$j" | jq -e ".projects[\"alpha-1\"].agents[]|select(.id==\"w4\")|.state==\"muerto\"" >/dev/null'
ok "pending msg to human = esperando-humano" 'echo "$j" | jq -e ".projects[\"alpha-1\"].agents[]|select(.id==\"w5\")|.state==\"esperando-humano\"" >/dev/null'
ok "pending msg to agent = esperando-agente" 'echo "$j" | jq -e ".projects[\"alpha-1\"].agents[]|select(.id==\"w6\")|.state==\"esperando-agente\"" >/dev/null'
ok "open decision = esperando-humano"    'echo "$j" | jq -e ".projects[\"alpha-1\"].agents[]|select(.id==\"w7\")|.state==\"esperando-humano\"" >/dev/null'
ok "report FAIL = bloqueado"             'echo "$j" | jq -e ".projects[\"beta-2\"].agents[0].state==\"bloqueado\"" >/dev/null'
ok "failing source -> error key"         'echo "$j" | jq -e ".projects[\"bad-3\"].error|length>0" >/dev/null && echo "$j" | jq -e ".projects[\"alpha-1\"]|has(\"error\")|not" >/dev/null'
ok "inbox: open decision + msg to human" 'echo "$j" | jq -e ".projects[\"alpha-1\"].inbox|length==3 and (map(select(.kind==\"decision\" and .from==\"w7\" and .title==\"Q\"))|length==1) and (map(select(.kind==\"message\" and .from==\"w5\"))|length==1)" >/dev/null'
ok "wait edges from pending messages"    'echo "$j" | jq -e ".projects[\"alpha-1\"].waits|sort_by(.from)==[{from:\"w5\",to:\"human\"},{from:\"w6\",to:\"other\"}]" >/dev/null'
ok "graph nodes: live or pending only"   'echo "$j" | jq -e ".projects[\"alpha-1\"].nodes|sort==[\"human\",\"other\",\"w1\",\"w5\",\"w6\",\"w7\"]" >/dev/null'
ok "inbox: project=<repo> matches name minus cksum" 'echo "$j" | jq -e ".projects[\"alpha-1\"].inbox|map(select(.title==\"Mine\"))|length==1" >/dev/null'
ok "inbox: other project excluded"      'echo "$j" | jq -e ".projects[\"alpha-1\"].inbox|map(select(.title==\"Other\"))|length==0" >/dev/null'
ok "page renders inbox and graph"        'curl -s "localhost:$P/" | grep -q "inbox" && curl -s "localhost:$P/" | grep -q "waits"'
ok "page served"                         'curl -s "localhost:$P/" | grep -q "state.json"'
ok "page polls every 5s"                 'curl -s "localhost:$P/" | grep -q "5000"'
ok "POST refused"                        '[ "$(curl -s -o /dev/null -w %{http_code} -X POST "localhost:$P/state.json")" != 200 ]'
ok "binds loopback only"                 '! ss -ltn | grep -q "0.0.0.0:$P\|\*:$P"'
exit $fail
