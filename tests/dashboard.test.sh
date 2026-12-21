#!/usr/bin/env bash
# Dashboard backend tests (needs the Postgres container: dashboard/db.sh starts it). Run: tests/dashboard.test.sh
set -euo pipefail
d=$(cd "$(dirname "$0")/../dashboard" && pwd)
DATABASE_URL=$("$d/db.sh") "$d/.venv/bin/python" "$d/backend/test_dashboard.py"
