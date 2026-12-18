#!/usr/bin/env python3
"""Summarise bench/motivation.sh runs (unmodified kernel, jbd2-motivation.bt traces).

Usage: scripts/motivation-summary.py results/motivation  > results/motivation/summary.md
Per workload and mode (no fast commit / fast commit), mean over reps (min-max in brackets) of:
  fsyncs, jbd2 commits, fsyncs per commit, handles per commit, logged blocks per commit
  (jbd2_run_stats blocks_logged: metadata + descriptor/revoke + commit blocks), journal KiB per fsync,
  fast commits and their blocks, median commit time (jbd2_start_commit -> end), median fsync latency.
"""
import glob, os, re, statistics as st, sys
from collections import defaultdict

def hist_median(lines, name):
    """Median from a bpftrace power-of-two histogram (lower bucket bound, in us)."""
    out, on = [], False
    for l in lines:
        if l.startswith('@'):
            on = l.startswith(name + ':')
            continue
        m = re.match(r'\[(\d+)(K|M)?, *\d+[KM]?\)\s+(\d+)', l)
        if on and m:
            v = int(m[1]) * {None: 1, 'K': 1024, 'M': 1024 ** 2}[m[2]]
            out.append((v, int(m[3])))
    n = sum(c for _, c in out)
    acc = 0
    for v, c in out:
        acc += c
        if acc >= n / 2:
            return v
    return None

def one(path):
    L = open(path, errors='replace').read().splitlines()
    R = [dict(re.findall(r'(\w+)=(\d+)', l)) for l in L if l.startswith('R ')]
    C = [int(re.search(r'commit_us=(\d+)', l)[1]) for l in L if l.startswith('C ')]
    F = [dict(re.findall(r'(\w+)=(-?\d+)', l)) for l in L if l.startswith('F ')]
    fs = next((int(l.split()[-1]) for l in L if l.startswith('@fsyncs:')), 0)
    # varmail: count fsyncs from the filebench report (fsyncfile2 + fsyncfile3 ops), as for the
    # patched runs; it does not depend on bpftrace printing its maps at exit.
    txt = open(path[:-6] + '.txt', errors='replace').read()
    fb = re.findall(r'^fsyncfile[23]\s+(\d+)ops', txt, re.M)
    if fb:
        fs = sum(map(int, fb))
    ops = re.search(r'IO Summary: +\d+ ops ([\d.]+) ops/s', txt)
    logged = sum(int(r['logged']) for r in R)
    fcb = sum(int(f['nblks']) for f in F)
    return dict(
        fsyncs=fs, commits=len(R),
        handles=st.mean(int(r['handles']) for r in R) if R else 0,
        blocks=st.mean(int(r['logged']) for r in R) if R else 0,
        kib_per_fsync=(logged + fcb) * 4 / fs if fs else 0,
        fc=len(F), fc_blocks=fcb,
        commit_us=st.median(C) if C else 0,
        fsync_us=hist_median(L, '@fsync_us'),
        logged_mib=(logged + fcb) * 4096 / 2**20,
        ops_s=float(ops[1]) if ops else 0)

def fmt(xs, d=1):
    m = st.mean(xs)
    return f"{m:.{d}f}" if max(xs) - min(xs) < 1e-9 else f"{m:.{d}f} ({min(xs):.{d}f}–{max(xs):.{d}f})"

def main(d):
    runs = defaultdict(list)
    for t in sorted(glob.glob(os.path.join(d, '*.trace'))):
        w, mode, _ = os.path.basename(t)[:-6].rsplit('_', 2)
        runs[(w, mode)].append(one(t))
    order = ['f1', 'f10', 'f100', 'varmail1', 'varmail10']
    cols = [('fsyncs', 0), ('commits', 0), ('handles', 1), ('blocks', 1), ('kib_per_fsync', 1),
            ('fc', 0), ('fc_blocks', 0), ('commit_us', 0), ('fsync_us', 0), ('logged_mib', 1), ('ops_s', 0)]
    print('| workload | mode | reps | ' + ' | '.join(c for c, _ in cols) + ' |')
    print('|' + '---|' * (len(cols) + 3))
    for w in order:
        for mode in ('nofc', 'fc'):
            rs = runs.get((w, mode))
            if not rs:
                continue
            cells = [fmt([r[c] or 0 for r in rs], p) for c, p in cols]
            print(f'| {w} | {mode} | {len(rs)} | ' + ' | '.join(cells) + ' |')
    # CSV for the report figure
    with open(os.path.join(d, 'summary.csv'), 'w') as f:
        f.write('workload,mode,rep,' + ','.join(c for c, _ in cols) + '\n')
        for (w, mode), rs in sorted(runs.items()):
            for i, r in enumerate(rs, 1):
                f.write(f'{w},{mode},{i},' + ','.join(str(r[c]) for c, _ in cols) + '\n')

if __name__ == '__main__':
    main(sys.argv[1] if len(sys.argv) > 1 else 'results/motivation')
