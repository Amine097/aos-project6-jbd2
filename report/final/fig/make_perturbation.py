#!/usr/bin/env python3
"""Perturbation figure and statistics for the report (Section Perturbation).

Reads the raw per-run CSV written by bench/measure-overhead.sh, writes
fig/perturbation.pdf and prints the numbers quoted in sec-perturbation.tex
(medians, min-max, Mann-Whitney U p-values, commits and logged bytes).

Run from anywhere:
  uv run -q --with scipy --with matplotlib python report/final/fig/make_perturbation.py
"""
import csv
import statistics
import sys
from collections import defaultdict
from pathlib import Path

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
from scipy.stats import mannwhitneyu

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[2]
CSV = ROOT / "results/perturbation/fsync_patched_vng20cpu_r15_20261213/runs.csv"
OUT = HERE / "perturbation.pdf"
FREQS = (1, 10, 100)
METRICS = (("bm_wall_s", "Run time"), ("commit_mean_us", "Commit latency"))


def load(path):
    runs = defaultdict(lambda: {0: [], 1: []})
    with open(path, newline="") as f:
        for r in csv.DictReader(f):
            if r["exit"] != "0":
                sys.exit(f"failed run in {path}: {r}")
            runs[int(r["freq"])][int(r["capture"])].append(r)
    return runs


def col(rows, key):
    return [float(r[key]) for r in rows]


def report(runs):
    print(f"source: {CSV.relative_to(ROOT)}")
    for f in FREQS:
        off, on = runs[f][0], runs[f][1]
        print(f"\n== f = {f}: {len(off)} off / {len(on)} on runs")
        for key in ("bm_wall_s", "user_s", "sys_s", "cpu", "commit_mean_us",
                    "commit_p99_us", "mem_peak_delta_kib"):
            if key == "cpu":
                a = [u + s for u, s in zip(col(off, "user_s"), col(off, "sys_s"))]
                b = [u + s for u, s in zip(col(on, "user_s"), col(on, "sys_s"))]
            else:
                a, b = col(off, key), col(on, key)
            ma, mb = statistics.median(a), statistics.median(b)
            p = mannwhitneyu(a, b, alternative="two-sided").pvalue
            overlap = max(a) >= min(b) and max(b) >= min(a)
            print(f"  {key:20s} off {ma:10.3f} [{min(a):.3f}, {max(a):.3f}]  "
                  f"on {mb:10.3f} [{min(b):.3f}, {max(b):.3f}]  "
                  f"change {100 * (mb / ma - 1):+5.1f} %  MWU p = {p:.3g}  "
                  f"ranges overlap: {overlap}")
        commits = {r["commits"] for r in off + on}
        lo, lb = col(off, "logged_bytes"), col(on, "logged_bytes")
        p = mannwhitneyu(lo, lb, alternative="two-sided").pvalue
        print(f"  commits (both modes): {sorted(commits)}")
        print(f"  logged blocks off median {statistics.median(lo) / 4096:.0f} "
              f"[{min(lo) / 4096:.0f}, {max(lo) / 4096:.0f}]  on median "
              f"{statistics.median(lb) / 4096:.0f} [{min(lb) / 4096:.0f}, {max(lb) / 4096:.0f}]  "
              f"MWU p = {p:.3g}")
        pc = col(on, "pre_copies")
        print(f"  pre_copies on: median {statistics.median(pc):.0f} [{min(pc):.0f}, {max(pc):.0f}]"
              f"  = {statistics.median(pc) / 4000:.1f} per fsync;  off: {sorted(set(col(off, 'pre_copies')))}")
        print(f"  pre_nomem (all runs): {sorted({r['pre_nomem'] for r in off + on})}")


def figure(runs):
    plt.rcParams.update({"font.size": 7, "axes.linewidth": 0.6, "pdf.fonttype": 42,
                         "xtick.major.width": 0.6, "ytick.major.width": 0.6})
    fig, ax = plt.subplots(figsize=(3.4, 2.2))
    styles = {"bm_wall_s": ("#222222", "o", -0.17), "commit_mean_us": ("#888888", "s", 0.17)}
    for key, label in METRICS:
        color, marker, dx = styles[key]
        for i, f in enumerate(FREQS):
            off, on = col(runs[f][0], key), col(runs[f][1], key)
            ref = statistics.median(off)
            for mode, vals, x in ((0, off, i + dx - 0.07), (1, on, i + dx + 0.07)):
                rel = [100 * (v / ref - 1) for v in vals]
                jitter = [x + 0.025 * ((k % 3) - 1) for k in range(len(rel))]
                ax.scatter(jitter, rel, s=5, marker=marker, linewidths=0.5,
                           facecolors=color if mode else "none", edgecolors=color,
                           alpha=0.7, zorder=2)
                med = statistics.median(rel)
                ax.hlines(med, x - 0.06, x + 0.06, colors=color, linewidth=1.4, zorder=3)
        # legend handles
        ax.scatter([], [], s=12, marker=marker, facecolors=color, edgecolors=color,
                   label=f"{label}, capture on")
        ax.scatter([], [], s=12, marker=marker, facecolors="none", edgecolors=color,
                   label=f"{label}, capture off")
    ax.axhline(0, color="black", linewidth=0.5, zorder=1)
    ax.set_xticks(range(len(FREQS)), [f"f = {f}" for f in FREQS])
    ax.set_xlim(-0.5, len(FREQS) - 0.5)
    ax.set_ylabel("Change vs. median, capture off (%)")
    ax.grid(axis="y", linewidth=0.3, color="#cccccc", zorder=0)
    ax.legend(fontsize=6, frameon=False, ncol=2, loc="lower center",
              bbox_to_anchor=(0.5, 1.0), handletextpad=0.2, columnspacing=0.8)
    for s in ("top", "right"):
        ax.spines[s].set_visible(False)
    fig.tight_layout(pad=0.3)
    fig.savefig(OUT)
    print(f"\nwrote {OUT.relative_to(ROOT)}")


if __name__ == "__main__":
    data = load(CSV)
    report(data)
    figure(data)
