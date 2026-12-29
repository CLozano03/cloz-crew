#!/usr/bin/env python3
"""score.py [days]: what a merged ticket that stayed costs, per project (default 30 days). Read-only.
Joins events.jsonl (project, ticket, merge) with usage.jsonl (cost) in $CLOZ_HOME; used by `cloz-usage-log score`.
Redone = a ticket named by a later ticket's `**Redoes:** <feature>/<NN-name>` line, or whose merged work was git-reverted."""
import collections, glob, json, os, re, subprocess, sys, time

HOME = os.environ.get("CLOZ_HOME") or os.path.expanduser("~/.local/state/cloz")
MERGE = re.compile(r"cloz: merge (\S+) into feat/(\S+)")

def rows(path):
    try:
        with open(path, errors="replace") as f:
            lines = f.readlines()
    except OSError:
        return
    for line in lines:
        try:
            r = json.loads(line)
        except ValueError:
            continue  # a line cut by a kill
        if isinstance(r, dict):
            yield r

def git(root, *a):
    return subprocess.run(["git", "-C", root, *a], capture_output=True, text=True, errors="replace")

def merged_by(root, sha):
    """(feature, id) of the cloz merge that brought sha in, or None."""
    log = git(root, "log", "--merges", "--reverse", "--format=%H %s", "--ancestry-path", f"{sha}..HEAD").stdout.splitlines()
    for line in [git(root, "log", "-1", "--format=%H %s", sha).stdout.strip(), *log]:
        m = MERGE.search(line)
        if m and git(root, "merge-base", "--is-ancestor", sha, line.split()[0] + "^1").returncode == 1:
            return m[2], m[1]

def redone(root):
    out = set()
    for f in glob.glob(f"{glob.escape(root)}/.scratch/*/issues/*.md"):
        with open(f, errors="replace") as t:
            out |= {tuple(x) for x in re.findall(r"^\*{0,2}Redoes:\*{0,2} *`?([\w.-]+)/([\w.-]+?)(?:\.md)?`?\s*$", t.read(), re.M)}
    for entry in git(root, "log", "--grep=^This reverts commit", "--format=%H%n%b%x00").stdout.split("\0"):
        undone = re.findall(r"^This reverts commit ([0-9a-f]{7,40})", entry, re.M)
        for sha in undone:
            ticket = merged_by(root, sha)
            if ticket and ticket != merged_by(root, entry.split()[0]):  # a worker undoing its own step is not a redo
                out.add(ticket)
    return out

def score(days):
    since = time.time() - days * 86400
    starts, merged = collections.defaultdict(list), collections.defaultdict(set)
    decisions = collections.Counter()
    for e in rows(f"{HOME}/events.jsonl"):
        kind, project = e.get("type"), e.get("project")
        if kind == "worker.started":
            starts[e.get("id")].append((e["ts"], project))
        elif e.get("ts", 0) < since:
            continue
        elif kind == "git.merge_completed" and not re.match(r"\d+-fix-", e["id"]):  # a fix is part of its ticket
            merged[project].add((e["feature"], e["id"]))
        elif kind == "decision.opened":
            decisions[project] += 1
    cost, blank = collections.Counter(), collections.Counter()
    for u in rows(f"{HOME}/usage.jsonl"):
        t = u.get("started") or 0
        near = min(starts.get(u.get("id"), []), key=lambda s: abs(s[0] - t), default=None)
        if t < since or near is None or abs(near[0] - t) > 120:  # ids repeat across projects: the start time tells them apart
            continue
        usd = (u.get("tokens") or {}).get("cost_usd")
        cost[near[1]] += usd or 0
        blank[near[1]] += usd is None
    for p in sorted(merged, key=lambda p: -len(merged[p])):
        bad = merged[p] & redone(p)
        yield p, len(merged[p]), sorted(bad), cost[p], blank[p], decisions[p]

if __name__ == "__main__":
    days = float(sys.argv[1]) if len(sys.argv) > 1 else 30
    print(f"{'PROJECT':24}{'MERGED':>7}{'REDONE':>7}{'USD':>9}{'USD/KEPT':>9}{'DECISIONS':>10}{'NO-COST':>8}")
    lost = []
    for p, n, bad, usd, blank, asked in score(days):
        kept = n - len(bad)
        print(f"{os.path.basename(p)[:23]:24}{n:7}{len(bad):7}{usd:9.2f}{(f'{usd / kept:.2f}' if kept else '-'):>9}{asked:10}{blank:8}")
        lost += [f"  redone: {f}/{i}" for f, i in bad]
    print(*lost, "(USD: every worker of the project, reviews, fixes and discarded work included, not the orchestrator; NO-COST: runs with"
          " no known cost; REDONE counts git reverts and `**Redoes:**` lines only)", sep="\n")
