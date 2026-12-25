#!/usr/bin/env bash
# Tests for the risk rules in scripts/risk.py. Run: tests/risk.test.sh
unset CLOZ_PUSH_URL CLOZ_PUSH_DESKTOP # never a real alert from a test
cd "$(dirname "$(readlink -f "$0")")/../scripts" && python3 - <<'PY'
from risk import classify as c
assert c([("docs/GUIDE.md", 10)]) == []
assert c([("src/a.py", 5), ("tests/a.test.py", 5)]) == []
assert c([("src/a.py", 5)]) == ["no-test"]
assert c([("skills/x/SKILL.md", 3)]) == ["no-test"]
assert "security" in c([("pi/extensions/guard.ts", 1), ("tests/g.test.sh", 1)])
assert "delivery" in c([("install.sh", 1)])
assert "large" in c([("docs/a.md", 401)])
assert c([]) == ["empty-diff"]
print("ok risk rules")
PY
