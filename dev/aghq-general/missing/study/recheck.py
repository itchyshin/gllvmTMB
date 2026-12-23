"""Second scoring of the missing-cell study, sharing no code with score.R.
Args: results.csv and estimates.csv (the per-fit files joined)."""
import csv, sys, math, statistics as st
from collections import defaultdict
rows = list(csv.DictReader(open(sys.argv[1]))); est = list(csv.DictReader(open(sys.argv[2])))
assert len(rows) == 900 == len({r["id"] for r in rows})
R = {(int(r["n"]), int(r["rep"]), r["arm"]): r for r in rows}
E = defaultdict(dict)
for e in est:
    n, rep, arm = e["id"][1:].split("-"); E[int(n), int(rep[1:]), arm][int(e["trait"])] = {k: float(v) for k, v in e.items() if k != "id"}
assert len(E) == 900 and all(len(v) == 8 for v in E.values())
good = lambda r: r["status"] == "ok" and r["converged"] == "TRUE"
T99 = 1.6603912   # 95% point of t with 99 degrees of freedom
def ci(x): m = st.fmean(x); h = T99 * st.stdev(x) / math.sqrt(len(x)); return m, m - h, m + h
ok = True
for n in (100, 300):
    for arm, lim in (("r10", 1.25), ("r30", 1.5), ("dep", 1.75)):
        d1, d2 = [], []
        for i in range(1, 101):
            a, f = E[n, i, arm], E[n, i, "full"]
            d1.append(st.fmean(a[t]["b"] - f[t]["b"] for t in a)); d2.append(st.fmean(a[t]["b"] + a[t]["v"] / 2 - f[t]["b"] - f[t]["v"] / 2 for t in a))
        c1, c2 = ci(d1), ci(d2)
        err = lambda k, col="err": [float(R[n, i, k][col]) if good(R[n, i, k]) else math.inf for i in range(1, 101)]
        ratio = st.median(err(arm)) / st.median(err("full")); fail = sum(not good(R[n, i, arm]) for i in range(1, 101))
        met = c1[1] > -.1 and c1[2] < .1 and c2[1] > -.05 and c2[2] < .05 and ratio <= lim and fail <= 2; ok &= met
        # AGHQ against Laplace on the same data, reported without a rule
        A, L = err(arm), err(arm, "err_lap"); wins = sum(x < y for x, y in zip(A, L))
        bias = {k: st.fmean(e[k] - e[t] for i in range(1, 101) for e in E[n, i, arm].values()) for k, t in (("b", "beta"), ("b_lap", "beta"), ("v", "var"), ("v_lap", "var"))}
        print(f"{n} {arm} M1 {c1[0]:.4f} [{c1[1]:.4f}, {c1[2]:.4f}] M2 {c2[0]:.4f} [{c2[1]:.4f}, {c2[2]:.4f}] M3 {ratio:.3f} M4 {fail} {'MET' if met else 'NOT MET'} | AGHQ closer than Laplace {wins}/100; bias against the truth:", ", ".join(f"{k} {v:+.3f}" for k, v in bias.items()))
s = [r for r in rows if r["best"] not in ("", "NA")]
gap = [float(r["nll"]) - float(r["best"]) for r in s]
print("M5 searched", len(s), "largest nll minus best", max(gap), "misses", sum(g > 1e-4 for g in gap), "failed starts", sum(20 - int(r["n_ok"]) for r in s))
print("ALL MET" if ok and len(s) == 400 and sum(g > 1e-4 for g in gap) <= 4 else "NOT ALL MET")
