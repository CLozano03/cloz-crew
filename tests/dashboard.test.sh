#!/usr/bin/env bash
# Dashboard backend tests (needs the Postgres container: dashboard/db.sh starts it). Run: tests/dashboard.test.sh
unset CLOZ_PUSH_URL CLOZ_PUSH_DESKTOP # never a real alert from a test
set -euo pipefail
d=$(cd "$(dirname "$0")/../dashboard" && pwd)
DATABASE_URL=$("$d/db.sh") "$d/.venv/bin/python" "$d/backend/test_dashboard.py"
