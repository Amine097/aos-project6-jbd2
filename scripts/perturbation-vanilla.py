#!/usr/bin/env python3
"""Compare the unmodified kernel (capture=v) with the patched kernel, capture off (0) and on (1).

Usage: uv run --with scipy python scripts/perturbation-vanilla.py <runs.csv> [...]
All CSVs come from bench/measure-overhead.sh (AOS_VANILLA=1 for the unmodified kernel), in one session
on one machine. Prints, per fsync frequency and metric, the median of each mode and the change of the
patched medians against the unmodified one, with a two-sided Mann-Whitney U p-value.
"""
import csv
import statistics as st
import sys
from collections import defaultdict

from scipy.stats import mannwhitneyu

METRICS = [("bm_wall_s", "run time (s)"), ("commit_mean_us", "mean commit latency (us)"),
           ("commits", "commits"), ("mem_peak_delta_kib", "peak memory growth (KiB)")]

runs = defaultdict(lambda: defaultdict(list))
for path in sys.argv[1:]:
    for r in csv.DictReader(open(path, newline="")):
        if r["exit"] != "0":
            sys.exit(f"{path}: failed run {r}")
        runs[int(r["freq"])][r["capture"]].append(r)

for f in sorted(runs):
    g = runs[f]
    print(f"## f = {f}: " + ", ".join(f"{k}: {len(v)} runs" for k, v in sorted(g.items())))
    print("| metric | unmodified | patched, off | patched, on | off vs unmod. (p) | on vs unmod. (p) |")
    print("|---|---:|---:|---:|---:|---:|")
    for key, label in METRICS:
        v = {m: [float(r[key]) for r in g[m]] for m in ("v", "0", "1") if g.get(m)}
        med = {m: st.median(x) for m, x in v.items()}
        cells = []
        for m in ("0", "1"):
            if m in v and "v" in v and med["v"]:
                p = mannwhitneyu(v[m], v["v"], alternative="two-sided").pvalue
                cells.append(f"{100 * (med[m] / med['v'] - 1):+.1f} % ({p:.2g})")
            else:
                cells.append("--")
        print(f"| {label} | " + " | ".join(f"{med[m]:.4g}" if m in med else "--" for m in ("v", "0", "1"))
              + " | " + " | ".join(cells) + " |")
    print()
