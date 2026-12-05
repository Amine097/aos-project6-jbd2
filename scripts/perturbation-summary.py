#!/usr/bin/env python3
"""Summarise bench/measure-overhead.sh: capture on (delta_stats=1) vs off (=0).

Usage: python3 scripts/perturbation-summary.py <runs.csv> [...]

For every fsync frequency, prints a Markdown table with the median [min, max] of each
metric for capture on and off, and the change of the medians (on relative to off).
Refuses incomplete data: fewer than 5 runs per mode, a failed run, or runs that did not
issue the same number of fsyncs.
"""
import csv
import statistics
import sys
from collections import defaultdict

METRICS = (
    ("bm_wall_s", "fsync_bm wall time (s)"),
    ("fsyncs_per_s", "Throughput (fsyncs/s)"),
    ("user_s", "User CPU (s)"),
    ("sys_s", "System CPU (s)"),
    ("commits", "jbd2 commits"),
    ("commit_mean_us", "Commit duration, mean (µs)"),
    ("commit_p50_us", "Commit duration, p50 (µs)"),
    ("commit_p99_us", "Commit duration, p99 (µs)"),
    ("mem_peak_delta_kib", "Peak used-memory growth (KiB)"),
    ("max_rss_kib", "fsync_bm max RSS (KiB)"),
    ("pre_copies", "Pre-image copies"),
)


def fmt(x):
    return f"{x:,.0f}" if abs(x) >= 1000 else f"{x:.3g}" if abs(x) < 10 else f"{x:.1f}"


def summarise(path):
    with open(path, newline="") as f:
        rows = list(csv.DictReader(f))
    groups = defaultdict(lambda: {"0": [], "1": []})
    for r in rows:
        if r["exit"] != "0":
            sys.exit(f"{path}: failed run f={r['freq']} rep={r['rep']} capture={r['capture']}")
        groups[int(r["freq"])][r["capture"]].append(r)
    out = [f"# Capture on vs off: `{path}`", ""]
    for freq in sorted(groups):
        on, off = groups[freq]["1"], groups[freq]["0"]
        if len(on) < 5 or len(off) < 5:
            sys.exit(f"{path}: f={freq} has {len(on)} on / {len(off)} off runs, need 5 each")
        fsyncs = {r["fsyncs"] for r in on + off}
        if len(fsyncs) != 1:
            sys.exit(f"{path}: f={freq} runs issued different fsync counts {sorted(fsyncs)}")
        out += [f"## f = {freq}: N = {on[0]['n']} files, {fsyncs.pop()} fsyncs, "
                f"{len(on)} runs per mode", "",
                "| Metric | Capture off | Capture on | Change of median |",
                "| --- | ---: | ---: | ---: |"]
        for key, label in METRICS:
            cells = []
            for runs in (off, on):
                v = [float(r[key]) for r in runs if r.get(key, "") != ""]
                cells.append((statistics.median(v), min(v), max(v)) if v else None)
            if None in cells:
                continue
            (m0, lo0, hi0), (m1, lo1, hi1) = cells
            change = f"{100 * (m1 / m0 - 1):+.1f} %" if m0 else "n/a"
            out.append(f"| {label} | {fmt(m0)} [{fmt(lo0)}, {fmt(hi0)}] | "
                       f"{fmt(m1)} [{fmt(lo1)}, {fmt(hi1)}] | {change} |")
        out.append("")
    return "\n".join(out)


def main():
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    print("\n".join(summarise(p) for p in sys.argv[1:]))


if __name__ == "__main__":
    main()
