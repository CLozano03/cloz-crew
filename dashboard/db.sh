#!/usr/bin/env bash
# db.sh -> makes sure the dashboard's Postgres is up and prints its DATABASE_URL (stdout). Idempotent.
# Uses the existing docker container ${CLOZ_PG_CONTAINER:-postgres-dev}: starts it if stopped, waits until ready, creates role+db `cloz` once.
# Credentials: ~/.config/cloz/dashboard.env (DATABASE_URL=...), created on first run with a random password. Nothing else in Postgres is touched.
set -euo pipefail
c=${CLOZ_PG_CONTAINER:-postgres-dev}; envf="${CLOZ_DASHBOARD_ENV:-$HOME/.config/cloz/dashboard.env}"
[ -f "$envf" ] && . "$envf" && [ -n "${DATABASE_URL:-}" ] && have=1 || have=0
docker inspect "$c" >/dev/null 2>&1 || { echo "db: container '$c' not found (set CLOZ_PG_CONTAINER)" >&2; exit 1; }
[ "$(docker inspect -f '{{.State.Running}}' "$c")" = true ] || { echo "db: starting $c" >&2; docker start "$c" >/dev/null; }
user=$(docker inspect -f '{{range .Config.Env}}{{println .}}{{end}}' "$c" | sed -n 's/^POSTGRES_USER=//p'); user=${user:-postgres}
for _ in $(seq 60); do docker exec "$c" pg_isready -U "$user" -q && break; sleep 1; done
docker exec "$c" pg_isready -U "$user" -q || { echo "db: $c not ready after 60s" >&2; exit 1; }
if [ "$have" = 0 ]; then
  pw=$(head -c 18 /dev/urandom | base64 | tr -d '/+=')
  port=$(docker port "$c" 5432/tcp | head -1 | sed 's/.*://'); [ -n "$port" ] || { echo "db: $c does not publish 5432 on the host" >&2; exit 1; }
  mkdir -p "$(dirname "$envf")"; ( umask 077; echo "DATABASE_URL=postgresql://cloz:$pw@127.0.0.1:$port/cloz" > "$envf" ); . "$envf"
fi
pw=$(sed 's|postgresql://cloz:\([^@]*\)@.*|\1|' <<<"$DATABASE_URL")
q() { docker exec -i "$c" psql -U "$user" -d postgres -qtAX "$@"; }
[ "$(q -c "select 1 from pg_roles where rolname='cloz'")" = 1 ] || q -c "create role cloz login password '$pw'" >/dev/null
[ "$(q -c "select 1 from pg_database where datname='cloz'")" = 1 ] || q -c "create database cloz owner cloz" >/dev/null
echo "$DATABASE_URL"
