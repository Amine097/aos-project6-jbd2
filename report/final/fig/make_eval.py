#!/usr/bin/env python3
"""Evaluation figures and table of the final report, from the per-run results.

Inputs (repo root):
  results/fsync/fsync_f{1,10,100}_rep{1..5}.txt         fsync_bm, 5 runs (Nils, part3 ceffdc9)
  results/varmail{1,10}_patched_2cpu_rep{1..5}.txt       varmail, 5 runs
  results/kcompile_patched_8cpu_rep{1..3}.txt            kernel build, 3 runs
  results/commits/fsync_f*_patched.commits.log            per-commit logged/needed, 1 run each
  results/varmail*_patched_2cpu_rep*.commits.log, results/kcompile_patched_8cpu_rep*.commits.log
Outputs: report/final/fig/eval.pdf (three panels) and eval-table.tex.

Usage: python3 report/final/fig/make_eval.py   (from the repo root)
"""
import glob
import os
import re
import statistics as st

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt  # noqa: E402

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "..", ".."))
R = os.path.join(ROOT, "results")
OUT = os.path.dirname(os.path.abspath(__file__))

# label, per-run txt glob, per-commit log glob, workload bytes per run (data.js)
W = [
    ("fsync_bm $f$=1",   "fsync/fsync_f1_rep*.txt",   "commits/fsync_f1_patched.commits.log",   8192000),
    ("fsync_bm $f$=10",  "fsync/fsync_f10_rep*.txt",  "commits/fsync_f10_patched.commits.log",  81920000),
    ("fsync_bm $f$=100", "fsync/fsync_f100_rep*.txt", "commits/fsync_f100_patched.commits.log", 819200000),
    ("varmail 1 thr.",   "varmail1_patched_2cpu_rep*.txt",  "varmail1_patched_2cpu_rep*.commits.log",  194223913),
    ("varmail 10 thr.",  "varmail10_patched_2cpu_rep*.txt", "varmail10_patched_2cpu_rep*.commits.log", 167215958),
    ("kernel build",     "kcompile_patched_8cpu_rep*.txt",  "kcompile_patched_8cpu_rep*.commits.log",  1682936455),
]
COLORS = ["#1b4f72", "#2e86c1", "#85c1e9", "#b03a2e", "#e59866", "#5b8c3a"]


def delta(path):
    txt = open(path, errors="replace").read()
    part = re.split(r"--\s*jbd2 delta[^\n]*\n", txt)[-1]
    d = {}
    for line in part.splitlines():
        t = line.split()
        if len(t) == 2 and t[1].isdigit():
            d[t[0]] = int(t[1])
    return d


def commits_raw(pattern):
    out = []
    for p in sorted(glob.glob(os.path.join(R, pattern))):
        for m in re.finditer(r"tid=\d+ logged=(\d+) needed=(\d+)", open(p).read()):
            if int(m[2]) > 0:
                out.append((int(m[1]), int(m[2])))
    return out


def pct(xs, q):
    xs = sorted(xs)
    return xs[min(len(xs) - 1, int(q * len(xs)))]


def commits(pattern):
    out = []
    for p in sorted(glob.glob(os.path.join(R, pattern))):
        for m in re.finditer(r"tid=\d+ logged=(\d+) needed=(\d+)", open(p).read()):
            lg, nd = int(m[1]), int(m[2])
            if nd > 0:
                out.append(lg / nd)
    return out


rows = []
for label, runs, clog, wbytes in W:
    ds = [delta(p) for p in sorted(glob.glob(os.path.join(R, runs)))]
    assert ds, runs
    bs = ds[0]["blocksize"]
    ratio = [d["logged_bytes"] / d["needed_bytes"] for d in ds]
    mean = {k: st.mean(d.get(k, 0) for d in ds) for k in ds[0]}
    frame = (mean["desc_blocks"] + mean["commit_blocks"] + mean["revoke_blocks"]) * bs
    rows.append(dict(
        label=label, runs=len(ds), wbytes=wbytes,
        logged=mean["logged_bytes"], needed=mean["needed_bytes"],
        ratio=mean["logged_bytes"] / mean["needed_bytes"], rmin=min(ratio), rmax=max(ratio),
        frame=frame, unchanged=mean["logged_bytes"] - frame - mean["needed_bytes"],
        txn=mean["transactions"], per_commit=commits(clog), raw=commits_raw(clog)))

# ---- figure: three panels side by side (figure*) ----
plt.rcParams.update({"pdf.fonttype": 42, "font.size": 7.5, "axes.spines.top": False, "axes.spines.right": False})
fig, ax = plt.subplots(1, 3, figsize=(7.0, 2.15), gridspec_kw=dict(width_ratios=[1.15, 1.0, 1.0]))
y = range(len(rows))[::-1]

# (a) per commit: needed and logged bytes (median, p10-p90), with the per-run ratio
a = ax[0]
for yi, r, c in zip(y, rows, COLORS):
    lg = [x[0] for x in r["raw"]]; nd = [x[1] for x in r["raw"]]
    for vals, mk, dy in ((nd, "o", 0.13), (lg, "s", -0.13)):
        lo, md, hi = pct(vals, 0.1), pct(vals, 0.5), pct(vals, 0.9)
        a.plot([lo, hi], [yi + dy, yi + dy], color=c, lw=1, alpha=0.6, zorder=1)
        a.scatter(md, yi + dy, color=c, marker=mk, s=16, zorder=2)
    a.text(pct(lg, 0.9) * 2.2, yi, f"{r['ratio']:.0f}$\\times$ ({r['rmin']:.0f}–{r['rmax']:.0f})",
           va="center", fontsize=6.3)
a.set_xscale("log")
a.set_xlim(10, 3e9)
a.set_yticks(list(y), [r["label"] for r in rows])
for t, c in zip(a.get_yticklabels(), COLORS):
    t.set_color(c)
a.set_xlabel("bytes per commit (log)")
a.set_title("(a) per commit: needed ($\\bullet$), logged ($\\blacksquare$)", fontsize=7.5)

# (b) per-commit CDF of logged/needed
b = ax[1]
for r, c in zip(rows, COLORS):
    xs = sorted(r["per_commit"])
    n = len(xs)
    b.step(xs, [(i + 1) / n for i in range(n)], where="post", color=c, lw=1.1, label=r["label"])
b.set_xscale("log")
b.set_xlabel("logged / needed, per commit (log)")
b.set_ylabel("fraction of commits")
b.set_title("(b) logged/needed per commit", fontsize=7.5)
# colours as in (a), whose labels carry them

# (c) where the logged bytes go
c_ = ax[2]
for yi, r in zip(y, rows):
    tot = r["logged"]
    parts = [r["needed"] / tot, r["unchanged"] / tot, r["frame"] / tot]
    left = 0
    for v, col in zip(parts, ["#c0392b", "#aab7b8", "#34495e"]):
        c_.barh(yi, v * 100, left=left, color=col, height=0.6)
        left += v * 100
    c_.text(101, yi, f"{100 * parts[0]:.1f}%", va="center", fontsize=6.5, color="#c0392b")
c_.set_yticks(list(y), [""] * len(rows))
c_.set_xlim(0, 112)
c_.set_xlabel("share of logged bytes (%)")
c_.set_title("(c) logged bytes; label: needed %", fontsize=7.5)
handles = [plt.Rectangle((0, 0), 1, 1, color=k) for k in ["#c0392b", "#aab7b8", "#34495e"]]
c_.legend(handles, ["needed", "unchanged bytes", "desc.+commit+revoke"], fontsize=6.3,
          frameon=False, loc="upper center", bbox_to_anchor=(0.45, -0.28), ncol=3)

fig.tight_layout(w_pad=0.6)
fig.savefig(os.path.join(OUT, "eval.pdf"), bbox_inches="tight")


# ---- table ----
def mb(x):
    return f"{x / 1e6:.1f}" if x < 1e8 else f"{x / 1e6:.0f}"


with open(os.path.join(OUT, "eval-table.tex"), "w") as f:
    f.write("% generated by report/final/fig/make_eval.py: means over runs\n")
    for r in rows:
        lab = r["label"].replace("_", "\\_").replace("fsync\\_bm $", "fsync\\_bm, $")
        f.write(f"    {lab} & {r['txn']:.0f} & {mb(r['wbytes'])} & {mb(r['logged'])} & "
                f"{r['needed'] / 1e6:.2f} & {r['ratio']:.0f} ({r['rmin']:.0f}--{r['rmax']:.0f}) & "
                f"{r['logged'] / r['wbytes']:.2f} \\\\\n")

for r in rows:
    pc = sorted(r["per_commit"])
    print(f"{r['label']:18} runs={r['runs']} ratio={r['ratio']:.1f} ({r['rmin']:.1f}-{r['rmax']:.1f}) "
          f"unchanged={100 * r['unchanged'] / r['logged']:.1f}% frame={100 * r['frame'] / r['logged']:.1f}% "
          f"needed={100 * r['needed'] / r['logged']:.2f}% logged/wl={r['logged'] / r['wbytes']:.2f} "
          f"needed/wl={r['needed'] / r['wbytes']:.4f} commits={len(pc)} p50={st.median(pc):.0f} min={pc[0]:.1f}")
