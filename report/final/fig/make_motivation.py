#!/usr/bin/env python3
"""Figure for the motivation section (unmodified Linux 7.1, with and without fast commit).

Usage: uv run --with matplotlib python report/final/fig/make_motivation.py
(a) journal KiB written per fsync, means over runs (results/motivation/summary.md; f=100 with fast
    commit = traced r1 + untraced r5, r6, see report Table 1 comment).
(b) fsync latency distribution (bpftrace power-of-two histogram @fsync_us), summed over runs.
"""
import glob, os, re
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt  # noqa: E402

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "..", ".."))
MOT = os.path.join(ROOT, "results", "motivation")
OUT = os.path.dirname(os.path.abspath(__file__))

W = ["1", "10", "100", "1", "10"]
NOFC = [24.0, 41.7, 223.6, 32.5, 16.0]
FC = [4.3, 7.6, 95.7, 9.6, 1.7]

def hist(path):
    out, on = {}, False
    for l in open(path, errors="replace"):
        if l.startswith("@"):
            on = l.startswith("@fsync_us:")
            continue
        m = re.match(r"\[(\d+)(K|M)?, *\d+[KM]?\)\s+(\d+)", l)
        if on and m:
            v = int(m[1]) * {None: 1, "K": 1024, "M": 1024 ** 2}[m[2]]
            out[v] = out.get(v, 0) + int(m[3])
    return out

def summed(pattern):
    tot = {}
    for p in sorted(glob.glob(os.path.join(MOT, pattern))):
        for k, v in hist(p).items():
            tot[k] = tot.get(k, 0) + v
    n = sum(tot.values())
    ks = sorted(tot)
    return ks, [tot[k] / n * 100 for k in ks]

plt.rcParams.update({"pdf.fonttype": 42, "font.size": 7.5, "axes.spines.top": False,
                     "axes.spines.right": False})
fig, (a, b) = plt.subplots(1, 2, figsize=(3.45, 1.95), gridspec_kw=dict(width_ratios=[1.25, 1]))
x = range(len(W))
a.bar([i - 0.2 for i in x], NOFC, 0.4, color="#1b4f72", label="jbd2 only")
a.bar([i + 0.2 for i in x], FC, 0.4, color="#e59866", label="fast commit")
for i in x:
    a.text(i - 0.2, NOFC[i] * 1.12, f"{NOFC[i]:.0f}", ha="center", fontsize=5.8)
    a.text(i + 0.2, FC[i] * 1.12, f"{FC[i]:.0f}" if FC[i] >= 10 else f"{FC[i]:.1f}", ha="center",
           fontsize=5.8)
a.set_yscale("log"); a.set_ylim(1, 2000)
a.set_xticks(list(x)); a.set_xticklabels(W, fontsize=6)
a.text(1, -0.22, "fsync_bm ($f$)", transform=a.get_xaxis_transform(), ha="center", fontsize=6)
a.text(3.6, -0.22, "varmail (thr.)", transform=a.get_xaxis_transform(), ha="center", fontsize=6)
a.set_ylabel("journal KiB per fsync")
a.set_title("(a) journal written per fsync", fontsize=7.5)
a.legend(fontsize=6, frameon=False, loc="upper left", ncol=2, handlelength=1, columnspacing=0.8)
for pat, col, lab in [("f1_nofc_r*.trace", "#1b4f72", "jbd2 only"), ("f1_fc_r*.trace", "#e59866", "fast commit")]:
    ks, ps = summed(pat)
    b.step([k / 1000 for k in ks], ps, where="post", color=col, label=lab, lw=1.2)
b.set_xscale("log", base=2); b.set_xlim(0.1, 64)
b.set_xticks([0.125, 1, 8, 64]); b.set_xticklabels(["0.125", "1", "8", "64"])
b.set_xlabel("fsync latency (ms), $f{=}1$")
b.set_ylabel("% of fsyncs")
b.set_title("(b) fsync latency", fontsize=7.5)
fig.tight_layout(pad=0.3, w_pad=0.6)
fig.savefig(os.path.join(OUT, "motivation.pdf"), bbox_inches="tight")
print("ok")
