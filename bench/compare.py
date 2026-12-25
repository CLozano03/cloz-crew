#!/usr/bin/env python3
"""compare.py A.tsv B.tsv: is B better than A on the same tickets? The rule is fixed before looking at data.
better: exact permutation test within each ticket, one-sided p <= 0.05.
cheaper: paired log-cost sign-flip p <= 0.05 and pass rate down at most 10 points (this does NOT prove "not worse")."""
import itertools, math, random, sys
from math import comb


def load(path):
    t = {}
    for line in open(path):
        c, _, res, _, cost = line.split("\t")[:5]
        if res != "error":
            t.setdefault(c, []).append((res == "pass", float(cost)))
    return t


def better_p(pairs):
    """pairs: (passes_a, n_a, passes_b, n_b). P(B's total passes >= observed) if labels were random inside each ticket."""
    dist = {0: 1.0}
    for ka, na, kb, nb in pairs:
        k, n = ka + kb, na + nb
        step = {x: comb(k, x) * comb(n - k, nb - x) / comb(n, nb) for x in range(max(0, nb - n + k), min(k, nb) + 1)}
        nxt = {}
        for s, p in dist.items():
            for x, q in step.items():
                nxt[s + x] = nxt.get(s + x, 0) + p * q
        dist = nxt
    obs = sum(kb for _, _, kb, _ in pairs)
    return sum(p for s, p in dist.items() if s >= obs)


def cheaper_p(logs):
    """One-sided sign-flip on per-ticket log(cost B / cost A). Exact up to 16 tickets, sampled above."""
    obs = sum(logs)
    if len(logs) <= 16:
        signs = list(itertools.product((1, -1), repeat=len(logs)))
    else:
        rnd = random.Random(0)
        signs = [[rnd.choice((1, -1)) for _ in logs] for _ in range(20000)]
    return sum(sum(s * x for s, x in zip(sg, logs)) <= obs + 1e-12 for sg in signs) / len(signs)


def main(a_path, b_path):
    a, b = load(a_path), load(b_path)
    pairs, logs, diff = [], [], []
    for c in sorted(a.keys() & b.keys()):
        ka, na = sum(p for p, _ in a[c]), len(a[c])
        kb, nb = sum(p for p, _ in b[c]), len(b[c])
        ca, cb = sum(x for _, x in a[c]) / na, sum(x for _, x in b[c]) / nb
        pairs.append((ka, na, kb, nb))
        diff.append(kb / nb - ka / na)
        ratio = cb / ca if ca and cb else 1.0
        logs.append(math.log(ratio))
        print(f"{c}\t{ka}/{na} -> {kb}/{nb}\tcost x{ratio:.2f}")
    if not pairs:
        sys.exit("no tickets in common")
    d, p, pc = sum(diff) / len(diff), better_p(pairs), cheaper_p(logs)
    print(f"{len(pairs)} tickets · pass {100 * d:+.0f} pts (p={p:.3f}) · cost x{math.exp(sum(logs) / len(logs)):.2f} (p={pc:.3f})")
    cheaper = pc <= 0.05 and d >= -0.10
    print("verdict:", " and ".join(v for v, on in (("BETTER", p <= 0.05), ("CHEAPER", cheaper)) if on) or "not proven")


if __name__ == "__main__":
    main(*sys.argv[1:3])
