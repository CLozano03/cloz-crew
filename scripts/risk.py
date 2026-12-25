#!/usr/bin/env python3
"""risk.py <base> <head> -> "high: reasons" or "low" for that diff in the current repo.
risk.py --backtest [--jevos]: replay the rules over past reviews in $CLOZ_HOME. Read-only; nothing in the flow calls this yet."""
import glob, os, re, subprocess, sys

LARGE = 400  # changed lines
RULES = {
    "security": r"auth|secret|credential|token(?!s\.(css|json))|guard|permission|polic|sandbox|^rules/|deny|allow",
    "delivery": r"install|bootstrap|deploy|(^|/)\.github/|gitlab-ci|docker|\.(service|timer)$|(^|/)package(-lock)?\.json$|lock\.(yaml|json)$|requirements.*\.txt$|\.tf$",
    "data": r"migrat|schema|\.sql$",
    "concurrency": r"lock(?!\.(yaml|json))|queue|mutex|heartbeat",
}
TEST = r"(^|/)(tests?|__tests__)/|\.(test|spec)\.|_test\.|(^|/)test_"
DOC = r"\.(md|mdx|rst|adoc|txt|png|jpg|svg)$"
AGENT_DOC = r"(^|/)(AGENTS|CLAUDE|SKILL)\.md$|^skills/"  # prose that changes agent behaviour

def classify(stats):
    """stats: [(path, changed_lines)] -> list of reasons; empty = low."""
    why = []
    paths = [p for p, _ in stats]
    for name, rx in RULES.items():
        if any(re.search(rx, p, re.I) and not re.search(TEST, p) for p in paths):
            why.append(name)
    if sum(n for _, n in stats) > LARGE:
        why.append("large")
    code = [p for p in paths if not re.search(TEST, p) and (not re.search(DOC, p) or re.search(AGENT_DOC, p))]
    if code and not any(re.search(TEST, p) for p in paths):
        why.append("no-test")
    if not paths:
        why.append("empty-diff")  # unknown is never low
    return why

def git(root, *a):
    return subprocess.run(["git", "-C", root, *a], capture_output=True, text=True, errors="replace")

def numstat(root, base, head):
    r = git(root, "diff", "--numstat", "--no-renames", base, head)
    if r.returncode:
        sys.exit(r.stderr.strip())
    return [(p, int(a.replace("-", "0")) + int(d.replace("-", "0"))) for a, d, p in (l.split("\t", 2) for l in r.stdout.splitlines())]

def read(p):
    try:
        with open(p, errors="replace") as f:
            return f.read()
    except OSError:
        return ""

def past_reviews(home):
    """yield (project, id, status, root, base, head) for reviews whose change can be recovered."""
    for r in sorted(glob.glob(f"{home}/*/inbox/*-review.md")):
        d, i = os.path.dirname(os.path.dirname(r)), os.path.basename(r)[:-10]
        m = re.search(r"^STATUS: *(\w+)", read(r), re.M)
        root = read(f"{d}/roots/{i}").strip()
        if not m or m[1] not in ("DONE", "FAIL") or not root or not os.path.isdir(root):
            continue
        head = git(root, "log", "--all", "-1", "--format=%H", "--fixed-strings", f"--grep=cloz: merge {i} into").stdout.strip()
        if not head:  # fall back to a commit the worker or reviewer named
            for s in re.findall(r"\b[0-9a-f]{7,40}\b", read(f"{d}/inbox/{i}.md") + read(r)):
                if not git(root, "cat-file", "-e", s + "^{commit}").returncode:
                    head = s
                    break
        if head and not git(root, "cat-file", "-e", head + "^1").returncode:
            yield os.path.basename(d).rsplit("-", 1)[0], i, m[1], root, head + "^1", head

def jevos(root, base, head, stats):
    state = "Files changed:\n" + "\n".join(f"{p} ({n} lines)" for p, n in stats[:40]) + "\n\n" + git(root, "diff", base, head).stdout[:4000]
    q = "Could a mistake in this change be hard to detect, hard to undo, or break something outside the change?"
    r = subprocess.run([os.path.join(os.path.dirname(os.path.realpath(__file__)), "jevos.sh"), "ask", state, q], capture_output=True, text=True)
    try:
        return float(r.stdout.strip())
    except ValueError:
        return None

def backtest(use_jevos):
    rows = []
    for proj, i, st, root, base, head in past_reviews(os.environ.get("CLOZ_HOME", os.path.expanduser("~/.local/state/cloz"))):
        stats = numstat(root, base, head)
        rows.append((proj, i, st, classify(stats), jevos(root, base, head, stats) if use_jevos else None))
    fails = sum(r[2] == "FAIL" for r in rows)
    print(f"reviews replayed: {len(rows)} (FAIL {fails}, DONE {len(rows) - fails})")
    def line(name, skip):
        s = [r for r in rows if skip(r)]
        print(f"{name:24} skips {len(s):3}/{len(rows)} reviews, misses {sum(r[2] == 'FAIL' for r in s):2}/{fails} FAIL")
    line("rules", lambda r: not r[3])
    if use_jevos:
        print(f"jevos answered {sum(r[4] is not None for r in rows)}/{len(rows)}")
        for t in (0.2, 0.3, 0.5, 0.7, 0.9):  # no answer counts as high
            line(f"rules + jevos >= {t}", lambda r: not r[3] and r[4] is not None and r[4] < t)
            line(f"jevos alone >= {t}", lambda r: r[4] is not None and r[4] < t)
        for st in ("FAIL", "DONE"):
            v = sorted(r[4] for r in rows if r[2] == st and r[4] is not None)
            if v:
                print(f"jevos median on {st}: {v[len(v) // 2]:.2f}")
    print("\nrule reasons (FAIL / all):")
    for n in [*RULES, "large", "no-test", "empty-diff"]:
        print(f"  {n:12} {sum(n in r[3] and r[2] == 'FAIL' for r in rows):3} / {sum(n in r[3] for r in rows)}")
    print("\nFAIL reviews the rules would skip:")
    for r in rows:
        if r[2] == "FAIL" and not r[3]:
            print(f"  {r[0]} {r[1]}")

if __name__ == "__main__":
    a = sys.argv[1:]
    if a[:1] == ["--backtest"]:
        backtest("--jevos" in a)
    elif len(a) == 2:
        why = classify(numstat(".", *a))
        print("high: " + ", ".join(why) if why else "low")
    else:
        sys.exit(__doc__)
