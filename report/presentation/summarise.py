#!/usr/bin/env python3
"""Turn raw result files into entries for data.js (prints to stdout, writes nothing).

  ./summarise.py totals  RUN.txt [RUN.txt ...]   mean of the /proc .../delta counters over the runs
  ./summarise.py commits COMMITS.log             per-commit quantiles (lines "tid=.. logged=.. needed=..")
"""
import json
import re
import sys

KEYS = ["transactions", "meta_blocks", "desc_blocks", "revoke_blocks", "commit_blocks",
        "known_blocks", "known_changed_bytes", "known_runs", "new_runs",
        "logged_bytes", "needed_bytes"]


def counters(path):
    d = {}
    for line in open(path):
        m = re.match(r"^(\w+) (\d+)$", line.strip())
        if m:
            d[m[1]] = int(m[2])
    if d.get("capture") != 1:
        sys.exit(f"{path}: capture is not 1, needed_bytes would be meaningless")
    return d


def totals(paths):
    runs = [counters(p) for p in paths]
    out = {"runs": len(runs)}
    for k in KEYS:
        out[k] = round(sum(r[k] for r in runs) / len(runs))
    print(json.dumps(out))


def commits(path):
    rows = [tuple(map(int, re.findall(r"=(\d+)", l))) for l in open(path) if l.startswith("tid=")]
    if rows[0][0] > 10:
        print(f"warning: first tid is {rows[0][0]}: the filesystem was not fresh", file=sys.stderr)
    out = {"commits": len(rows)}
    for i, k in ((1, "logged"), (2, "needed")):
        v = sorted(r[i] for r in rows)
        # quantiles 0, 1, ..., 100 %
        out[k] = [v[min(len(v) - 1, int(len(v) * q / 100))] for q in range(101)]
    out["min_ratio"] = round(min(r[1] / r[2] for r in rows if r[2]), 1)
    print(json.dumps(out))


if len(sys.argv) < 3 or sys.argv[1] not in ("totals", "commits"):
    sys.exit(__doc__)
totals(sys.argv[2:]) if sys.argv[1] == "totals" else commits(sys.argv[2])
