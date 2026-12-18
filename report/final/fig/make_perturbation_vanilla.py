#!/usr/bin/env python3
"""Figure 4: second perturbation session, unmodified v7.1 vs patched kernel with capture off and on.

uv run -q --with matplotlib python report/final/fig/make_perturbation_vanilla.py
Data: results/perturbation/fsync_{vanilla_a,vanilla_b}_vng20cpu_20261218 (unmodified, 15 + 15 runs per
frequency) and fsync_patched_vng20cpu_r15{b,c}_20261218 (patched, capture off/on, 15 per mode, 14 at f=1).
"""
import csv
import statistics as st
from collections import defaultdict
from pathlib import Path

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt  # noqa: E402

HERE = Path(__file__).resolve().parent
P = HERE.parents[2] / "results/perturbation"
SETS = ["fsync_vanilla_a_vng20cpu_20261218", "fsync_vanilla_b_vng20cpu_20261218",
        "fsync_patched_vng20cpu_r15b_20261218", "fsync_patched_vng20cpu_r15c_20261218"]
runs = defaultdict(lambda: defaultdict(list))
for s in SETS:
    for r in csv.DictReader(open(P / s / "runs.csv", newline="")):
        assert r["exit"] == "0"
        runs[int(r["freq"])][r["capture"]].append(r)

plt.rcParams.update({"font.size": 7, "pdf.fonttype": 42, "axes.linewidth": 0.6})
fig, axs = plt.subplots(1, 2, figsize=(3.45, 1.75), sharey=True)
MODES = [("v", "unmodified", "#7f7f7f"), ("0", "patched, capture off", "#2e86c1"),
         ("1", "patched, capture on", "#d35400")]
for ax, (key, title) in zip(axs, [("bm_wall_s", "run time"), ("commit_mean_us", "mean commit latency")]):
    for i, f in enumerate((1, 10, 100)):
        ref = st.median(float(r[key]) for r in runs[f]["v"])
        for j, (m, lab, c) in enumerate(MODES):
            rel = [100 * (float(r[key]) / ref - 1) for r in runs[f][m]]
            x = i + (j - 1) * 0.27
            ax.scatter([x + 0.03 * ((k % 3) - 1) for k in range(len(rel))], rel, s=4, color=c, alpha=0.55,
                       linewidths=0, label=lab if i == 0 else None, zorder=2)
            ax.hlines(st.median(rel), x - 0.1, x + 0.1, color=c, lw=1.5, zorder=3)
    ax.axhline(0, color="black", lw=0.5, zorder=1)
    ax.set_xticks(range(3), ["$f$=1", "$f$=10", "$f$=100"])
    ax.set_title(title, fontsize=7)
    ax.grid(axis="y", lw=0.3, color="#dddddd", zorder=0)
    for s in ("top", "right"):
        ax.spines[s].set_visible(False)
axs[0].set_ylabel("vs. unmodified median (%)")
axs[0].set_ylim(-8, 10)
fig.legend(*axs[0].get_legend_handles_labels(), fontsize=6, frameon=False, ncol=3, loc="upper center",
           bbox_to_anchor=(0.5, 1.06), handletextpad=0.1, columnspacing=0.8, markerscale=2.5)
fig.tight_layout(pad=0.3, rect=(0, 0, 1, 0.93))
fig.savefig(HERE / "perturbation-vanilla.pdf", bbox_inches="tight")
print("ok")
