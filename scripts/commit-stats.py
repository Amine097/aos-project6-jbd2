#!/usr/bin/env python3
"""Per-commit journal statistics over X fsyncs (TA key measure, 18 Nov sync).

  scripts/commit-stats.py [--md] SPEC [SPEC ...]
  SPEC = label:commits.log[:fsyncs[:workload_bytes]]

commits.log has one line per jbd2 commit, "tid=<tid> logged=<bytes> needed=<bytes>"
(bench/trace-commits.sh, or the bpftrace one-liner of Part 3). When fsyncs or workload_bytes
are left out, they are read from the "# writes:" footer of bench/trace-commits.sh if present,
otherwise shown as "-".

For each workload: the number of real commits for X fsyncs, the per-commit distribution
(p10 / p50 / p90 / max) of logged and needed (minimum) bytes, the workload bytes per commit
(mean: the workload is not traced per commit), and the totals and ratios.
"""
import re
import sys


def q(v, p):
    return v[min(len(v) - 1, int(len(v) * p / 100))]


def load(spec):
    parts = spec.split(":")
    label, path = parts[0], parts[1]
    fsyncs = int(parts[2]) if len(parts) > 2 and parts[2] else None
    wbytes = int(parts[3]) if len(parts) > 3 and parts[3] else None
    rows = []
    for line in open(path):
        m = re.match(r"tid=(\d+) logged=(\d+) needed=(\d+)", line)
        if m:
            rows.append(tuple(map(int, m.groups())))
        m = re.match(r"# writes: .*write_bytes=(\d+)", line)
        if m and wbytes is None:
            wbytes = int(m[1])
    if not rows:
        sys.exit(f"{path}: no commit lines")
    return label, path, rows, fsyncs, wbytes


def fmt(n):
    if n is None:
        return "-"
    for unit, div in (("GB", 1e9), ("MB", 1e6), ("KB", 1e3)):
        if n >= div:
            return f"{n / div:.1f} {unit}"
    return f"{n:.0f} B"


def main(argv):
    md = "--md" in argv
    specs = [a for a in argv if a != "--md"]
    if not specs:
        sys.exit(__doc__)
    hdr = ["workload", "fsyncs", "commits", "fsyncs/commit",
           "logged/commit p10 p50 p90 max", "needed/commit p10 p50 p90 max",
           "workload/commit (mean)", "logged total", "needed total", "workload total",
           "logged/needed", "logged/workload", "needed/workload", "min logged/needed per commit"]
    out = []
    for spec in specs:
        label, path, rows, fsyncs, wb = load(spec)
        n = len(rows)
        lg = sorted(r[1] for r in rows)
        nd = sorted(r[2] for r in rows)
        L, N = sum(lg), sum(nd)
        ratios = [r[1] / r[2] for r in rows if r[2]]
        out.append([
            label, fsyncs if fsyncs is not None else "-", n,
            f"{fsyncs / n:.2f}" if fsyncs else "-",
            " / ".join(fmt(q(lg, p)) for p in (10, 50, 90)) + " / " + fmt(lg[-1]),
            " / ".join(fmt(q(nd, p)) for p in (10, 50, 90)) + " / " + fmt(nd[-1]),
            fmt(wb / n) if wb else "-",
            fmt(L), fmt(N), fmt(wb),
            f"{L / N:.0f}x" if N else "-",
            f"{L / wb:.2f}" if wb else "-",
            f"{N / wb:.4f}" if wb else "-",
            f"{min(ratios):.1f}x" if ratios else "-",
        ])
    if md:
        print("| " + " | ".join(hdr) + " |")
        print("|" + "---|" * len(hdr))
        for r in out:
            print("| " + " | ".join(map(str, r)) + " |")
    else:
        for r in out:
            for h, v in zip(hdr, r):
                print(f"{h:32} {v}")
            print()


main(sys.argv[1:])
