#!/usr/bin/env python3
"""Summarize existing CS-477 jbd2 Part 2 evidence; never run workloads/devices.

Usage: python3 scripts/part2-audit.py [--repo .] [--vanilla-csv PATH --patched-csv PATH]
Outputs a Markdown status report to stdout. Works with Python's standard library.
"""
from __future__ import annotations
import argparse
import csv
import math
from pathlib import Path
import re
import statistics
import sys

METRICS = (
    ("wall_seconds", "Wall time (s)"),
    ("user_seconds", "User CPU time (s)"),
    ("sys_seconds", "System CPU time (s)"),
    ("fsyncs_per_second", "Fsyncs/s"),
    ("commit_ewma_us", "Final journal commit EWMA (µs)"),
)
MATCH_FIELDS = (
    "machine", "vm", "cpu", "vcpus", "memtotal", "device_uuid",
    "binary_sha256", "N", "mount_options", "filesystem_features", "timing_scope",
)


def key_values(path: Path):
    result = {}
    for line in path.read_text(errors="replace").splitlines():
        if "=" in line:
            k, v = line.split("=", 1)
            result[k.strip()] = v.strip()
    return result

def markdown_table(headers, rows):
    return "\n".join(["| " + " | ".join(headers) + " |", "| " + " | ".join("---" for _ in headers) + " |"] + ["| " + " | ".join(str(x).replace("|", "\\|") for x in row) + " |" for row in rows])

def read_csv(path: Path):
    with path.open(newline="", encoding="utf-8") as f:
        rows = list(csv.DictReader(f))
    if len(rows) < 5:
        raise ValueError(f"Fewer than five repetitions in {path}")
    if any(r.get("exit_code") != "0" for r in rows):
        raise ValueError(f"Benchmark failure in {path}")
    if len({r.get("run") for r in rows}) != len(rows):
        raise ValueError(f"Duplicate repetition in {path}")
    counts = {int(r["fsyncs"]) for r in rows}
    if len(counts) != 1 or min(counts) <= 0:
        raise ValueError(f"Missing or inconsistent fsync count in {path}")
    return rows


def timing_values(rows, key):
    values = [float(row[key]) for row in rows]
    if any(not math.isfinite(value) or value < 0 for value in values):
        raise ValueError(f"Invalid measurement for {key}")
    return values


def describe(rows, key):
    values = timing_values(rows, key)
    return f"{statistics.median(values):.3f} [{min(values):.3f}, {max(values):.3f}]"


def timing_comparison(vanilla, patched):
    a, b = read_csv(vanilla), read_csv(patched)
    meta_a = key_values(vanilla.with_name(vanilla.name.removesuffix(".runs.csv") + ".metadata.txt"))
    meta_b = key_values(patched.with_name(patched.name.removesuffix(".runs.csv") + ".metadata.txt"))
    mismatch = [key for key in MATCH_FIELDS if not meta_a.get(key) or meta_a.get(key) != meta_b.get(key)]
    if mismatch:
        raise ValueError("Missing or mismatched measurement metadata for: " + ", ".join(mismatch))
    if not meta_a.get("kernel_build") or not meta_b.get("kernel_build"):
        raise ValueError("Missing kernel build identity")
    if meta_a["kernel_build"] == meta_b["kernel_build"] and meta_a.get("kernel") == meta_b.get("kernel"):
        raise ValueError("Both runs have the same recorded kernel build identity")
    if a[0]["fsyncs"] != b[0]["fsyncs"]:
        raise ValueError("Different effective fsync counts")
    rows = []
    for key, label in METRICS:
        base = statistics.median(timing_values(a, key))
        new = statistics.median(timing_values(b, key))
        pct = f"{100 * (new / base - 1):+.2f}%" if base else "undefined"
        rows.append((label, describe(a, key), describe(b, key), pct))
    return markdown_table(["Metric", "Vanilla", "Patched", "Median change"], rows)


def report(root: Path, vanilla: Path | None, patched: Path | None, timing: Path | None):
    correctness = root / "results/correctness"
    validation = sorted((root / "results").glob("part2-validation-*"))
    lines = ["# Part 2 — evidence audit", "", "Generated from files in this checkout. Each status refers to the evidence in its row.", ""]
    lines += ["## jbd2 /proc crosschecks", ""]
    crosschecks = sorted(correctness.rglob("*.summary.txt")) if correctness.exists() else []
    crosschecks = [p for p in crosschecks if "crosscheck" in p.name]
    if crosschecks:
        rows = []
        for path in crosschecks:
            vals = key_values(path)
            comparison = vals.get("comparison", "UNKNOWN")
            status = "REVIEW"
            if comparison == "PASS" and vals.get("bpftrace_exit") == "0" and int(vals.get("contiguous_tids", 0)) > 0:
                status = "PASS"
            elif comparison == "FAIL":
                status = "FAIL"
            elif comparison.startswith("PASS"):
                status = "HISTORICAL COUNT MATCH"
            rows.append((str(path.relative_to(root)), vals.get("kernel", "?"), vals.get("trace_transactions", "?"), vals.get("proc_transaction_delta", "?"), status))
        lines.append(markdown_table(["Evidence", "Kernel", "BPF transactions", "/proc delta", "Result"], rows))
    else:
        lines.append("NOT RUN / no crosscheck summary found.")
    lines += ["", "Note: `/proc/fs/jbd2/*/info` averages are cumulative and rounded; their differences are not exact per-workload sums.", "", "## xfstests", ""]
    status_files = sorted((correctness / "xfstests").rglob("*.status.txt")) if (correctness / "xfstests").exists() else []
    if status_files:
        rows = []
        for path in status_files:
            vals = key_values(path)
            log = path.with_name(path.name.replace(".status.txt", ".check.log"))
            snippet = ""
            if log.exists():
                matches = [line.strip() for line in log.read_text(errors="replace").splitlines() if re.search(r"\b(?:Failures|Failed|Not run)\s*:", line, flags=re.I)]
                snippet = "; ".join(matches[-4:])[:180] or "See full check log"
            rows.append((str(path.relative_to(root)), vals.get("exit_code", "?"), snippet or "No check log found", vals.get("outcome", "REVIEW")))
        lines.append(markdown_table(["Evidence", "Exit code", "Failure/skip indications", "Result"], rows))
        lines.append("Review each failing test, `.out.bad`, `.full`, and skips manually against vanilla. Exit code alone cannot certify a pass.")
    else:
        lines.append("NOT RUN / no xfstests results found.")
        for run in validation:
            attempt = run / "environment/runtime-attempt.txt"
            if attempt.is_file() and "interactive authentication is required" in attempt.read_text():
                lines.append(f"Sudo authentication blocked execution. [Preflight](../{attempt.relative_to(root)})")
    lines += ["", "## CrashMonkey", ""]
    crash_status = sorted((correctness / "crashmonkey").rglob("*.status.txt")) if (correctness / "crashmonkey").exists() else []
    if crash_status:
        rows = []
        for path in crash_status:
            vals = key_values(path)
            rows.append((str(path.relative_to(root)), vals.get("exit_code", "?"), "REVIEW checker and per-workload logs"))
        lines.append(markdown_table(["Evidence", "Exit code", "Result"], rows))
    else:
        lines.append("NOT RUN / no CrashMonkey checker results found.")
        for run in validation:
            state = run / "crashmonkey/build-state.txt"
            log = run / "crashmonkey/module-access-ok.log"
            if state.is_file() and key_values(state).get("module_build") == "FAIL" and log.is_file():
                lines.append(f"The kernel module build failed. [Compiler log](../{log.relative_to(root)})")
    lines += ["", "## Performance comparison", ""]
    if vanilla and patched:
        lines.append(timing_comparison(vanilla, patched))
        lines.append("\nConfirm the exact source commit and config for each boot. The journal value is an exponentially weighted average.")
    else:
        lines.append("NOT COMPARABLE without a matched vanilla and patched pair.")
    lines += ["", "## Recorded timing runs", ""]
    candidates = [timing] if timing else sorted((root / "results/perturbation").rglob("*.runs.csv"))
    for path in candidates:
        name = path.resolve().relative_to(root) if path.resolve().is_relative_to(root) else path
        lines.append(f"- `{name}`")
        try:
            trials = read_csv(path)
            rows = []
            for key, label in METRICS:
                if key == "commit_ewma_us" and key not in trials[0]:
                    key = "commit_average_us"
                rows.append((label, describe(trials, key)))
            scope = "fsync_bm process" if "commit_ewma_us" in trials[0] else "legacy runner, including setup and sync"
            lines += [f"  - {len(trials)} repetitions, {trials[0]['fsyncs']} fsyncs per repetition, {scope}.", ""]
            lines.append(markdown_table(["Metric", "Median [min, max]"], rows))
            lines.append("")
        except (ValueError, KeyError) as exc:
            if timing:
                raise
            lines.append(f"  - REVIEW `{exc}`")
    if not candidates:
        lines.append("NOT RUN / no timing CSV found.")
    review = root / "report/part2-correctness-perturbation.md"
    reviewed = "x" if review.is_file() and "## Patch review" in review.read_text() else " "
    lines += ["", "## Final correctness conditions", "", "- [ ] Same xfstests group and explicit exclusions executed on *clean vanilla* and each patch version.", "- [ ] Every patched failure checked against baseline; new failures investigated.", "- [ ] CrashMonkey workloads and checker logs reviewed on vanilla and patched; compatibility confirmed.", "- [ ] Five or more performance trials for each kernel on one measurement machine, identical setup.", f"- [{reviewed}] Code review: image lifetime, locking, transaction scoping, abort/error paths, frozen copy handling, revoke bytes.", "- [ ] Boot/runtime jbd2 debug checks and any intended kmemleak/lockdep evidence recorded.", "", "This audit does not conclude that the kernel is correct or that it is performance-neutral."]
    return "\n".join(lines) + "\n"

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--repo", type=Path, default=Path("."))
    parser.add_argument("--vanilla-csv", type=Path)
    parser.add_argument("--patched-csv", type=Path)
    parser.add_argument("--timing-csv", type=Path)
    parser.add_argument("--output", type=Path, help="optional Markdown output file")
    args = parser.parse_args()
    if bool(args.vanilla_csv) != bool(args.patched_csv):
        parser.error("provide BOTH --vanilla-csv and --patched-csv")
    root = args.repo.resolve()
    try:
        output = report(root, args.vanilla_csv, args.patched_csv, args.timing_csv)
    except (ValueError, OSError, KeyError) as exc:
        parser.error(str(exc))
    if args.output:
        args.output.parent.mkdir(parents=True, exist_ok=True)
        args.output.write_text(output, encoding="utf-8")
        print(f"Wrote {args.output}")
    else:
        print(output, end="")
    return 0

if __name__ == "__main__":
    sys.exit(main())
