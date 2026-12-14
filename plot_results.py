# Co-authored with Gemini (exact model unknown), for the main structure of this file and advice on how to present the data. The final graphs and numbers were verified by humans, and visual tweaks were done by humans.
#!/usr/bin/env python3
"""
Standalone script to generate JBD2 analysis graphs and summary tables from log/txt files.

Usage:
    python3 plot_results.py --results-dir ./results --out-dir ./figures
"""

import argparse
import glob
import os
import re
from pathlib import Path

import matplotlib.pyplot as plt
import matplotlib.ticker as ticker
import numpy as np
import pandas as pd

EXPECTED_WORKLOADS = [
    "fsync (f=1)",
    "fsync (f=10)",
    "fsync (f=100)",
    "varmail1",
    "varmail10",
    "kcompile",
]


def canonical_workload_name(raw: str) -> str:
    s = raw.strip().lower()
    if "kcompile" in s:
        return "kcompile"
    if "varmail" in s:
        m = re.search(r"varmail[_\-]?(\d+)", s)
        return f"varmail{m.group(1)}" if m else "varmail"
    if "fsync" in s:
        m = re.search(r"(?:freq=|f=|\bf)(\d+)", s)
        return f"fsync (f={m.group(1)})" if m else "fsync"
    return raw.strip()


def sort_workloads(wls) -> list:
    order_map = {w: i for i, w in enumerate(EXPECTED_WORKLOADS)}
    return sorted(wls, key=lambda w: (order_map.get(w, len(EXPECTED_WORKLOADS)), w))


def format_bytes_short(b: float) -> str:
    if b < 1024:
        return f"{b:.0f} B"
    if b < 1024 ** 2:
        val = b / 1024.0
        return f"{val:.1f} KB".replace(".0 KB", " KB") if val < 10 else f"{val:.0f} KB"
    if b < 1024 ** 3:
        val = b / (1024.0 ** 2)
        return f"{val:.1f} MB".replace(".0 MB", " MB") if val < 10 else f"{val:.0f} MB"
    val = b / (1024.0 ** 3)
    return f"{val:.1f} GB".replace(".0 GB", " GB")


def parse_commit_log(filepath: str) -> pd.DataFrame:
    """Parse lines like: tid=2690 logged=45056 needed=106"""
    rows = []
    pat = re.compile(r"tid=(\d+)\s+logged=(\d+)\s+needed=(\d+)")
    with open(filepath, "r", encoding="utf-8", errors="replace") as f:
        for line in f:
            m = pat.search(line)
            if m:
                rows.append({
                    "tid": int(m.group(1)),
                    "logged": int(m.group(2)),
                    "needed": int(m.group(3)),
                })
    return pd.DataFrame(rows)


def parse_write_log(filepath: str) -> dict:
    """Parse @wr_bytes / write_bytes and @wr_calls / write_calls from write logs."""
    with open(filepath, "r", encoding="utf-8", errors="replace") as f:
        text = f.read()

    m_bytes = re.search(r"(?:@wr_bytes:|write_bytes=)\s*(\d+)", text)
    m_calls = re.search(r"(?:@wr_calls:|write_calls=)\s*(\d+)", text)
    return {
        "workload_bytes": int(m_bytes.group(1)) if m_bytes else None,
        "write_calls": int(m_calls.group(1)) if m_calls else None,
    }


def infer_workload_name(filename: str) -> str:
    base = os.path.basename(filename).lower()
    if "kcompile" in base:
        return "kcompile"
    if "varmail" in base:
        m = re.search(r"varmail[_\-]?(\d+)", base)
        return f"varmail{m.group(1)}" if m else "varmail"
    if "fsync" in base:
        m = re.search(r"f(\d+)", base)
        return f"fsync (f={m.group(1)})" if m else "fsync"
    return Path(filename).stem


def parse_summary_txt(filepath: str) -> dict:
    """Parse run summary .txt files including -- jbd2 delta key/value pairs."""
    with open(filepath, "r", encoding="utf-8", errors="replace") as f:
        text = f.read()

    meta = {"file": os.path.basename(filepath)}

    m_fsync = re.search(r"==\s*fsync_bm\s+N=(\d+)\s+size=(\d+)\s+freq=(\d+)", text)
    if m_fsync:
        meta["workload"] = f"fsync (f={m_fsync.group(3)})"
        meta["num_files"] = int(m_fsync.group(1))
        meta["file_size_bytes"] = int(m_fsync.group(2))
        meta["inferred_workload_bytes"] = int(m_fsync.group(1)) * int(m_fsync.group(2))

    m_varmail = re.search(r"==\s*varmail\s+label=(\S+)\s+workload=(\S+)", text)
    if m_varmail:
        meta["workload"] = canonical_workload_name(m_varmail.group(1))

    if re.search(r"==\s*kcompile", text):
        meta["workload"] = "kcompile"

    m_issued = re.search(r"(\d+)\s+fsyncs issued,\s+total time\s+([\d.]+)\s+seconds", text)
    if m_issued:
        meta["fsyncs_issued"] = int(m_issued.group(1))
        meta["total_time_s"] = float(m_issued.group(2))

    m_wall = re.search(r"wall_time_seconds:\s*([\d.]+)", text)
    if m_wall:
        meta["wall_time_s"] = float(m_wall.group(1))

    delta_parts = re.split(r"--\s*jbd2 delta[^\n]*\n", text)
    if len(delta_parts) > 1:
        for line in delta_parts[1].splitlines():
            toks = line.strip().split()
            if len(toks) == 2 and toks[1].isdigit():
                meta[toks[0]] = int(toks[1])

    if "known_changed_bytes" in meta and "new_nonzero_bytes" in meta:
        meta["min_lower_bound_bytes"] = (
            meta["known_changed_bytes"]
            + meta["new_nonzero_bytes"]
            + meta.get("revoke_record_bytes", 0)
        )

    return meta


def load_data(results_dir: str):
    commit_dfs = {}
    write_stats = {}
    summaries = []

    for path in sorted(glob.glob(os.path.join(results_dir, "*"))):
        if not os.path.isfile(path):
            continue
        fname = os.path.basename(path)
        wl = infer_workload_name(fname)

        if "commits" in fname and fname.endswith(".log"):
            df = parse_commit_log(path)
            if not df.empty:
                df["workload"] = wl
                commit_dfs.setdefault(wl, []).append(df)
        elif "writes" in fname and fname.endswith(".log"):
            w = parse_write_log(path)
            if w["workload_bytes"] is not None:
                write_stats.setdefault(wl, []).append(w)
        elif fname.endswith(".txt"):
            s = parse_summary_txt(path)
            s["workload"] = canonical_workload_name(s.get("workload", wl))
            summaries.append(s)

    merged_commits = {k: pd.concat(v, ignore_index=True) for k, v in commit_dfs.items()}
    summary_df = pd.DataFrame(summaries)
    return merged_commits, write_stats, summary_df


def plot_commit_cdf(commit_dfs: dict, out_dir: str):
    if not commit_dfs:
        return
    ordered_keys = sort_workloads(commit_dfs.keys())
    items = [(k, commit_dfs[k]) for k in ordered_keys]
    n = len(items)
    ncols = min(3, n)
    nrows = int(np.ceil(n / ncols))
    fig, axes = plt.subplots(nrows, ncols, figsize=(5.4 * ncols, 4.3 * nrows), sharey=True, squeeze=False)

    for idx, (wl, df) in enumerate(items):
        r, c = divmod(idx, ncols)
        ax = axes[r][c]
        for col, label, color, ls in [
            ("logged", "Logged bytes / commit", "#1f77b4", "-"),
            ("needed", "Minimum (delta) bytes / commit", "#d95f02", "--"),
        ]:
            vals = np.sort(df[col].to_numpy())
            vals = vals[vals > 0]
            if len(vals) == 0:
                continue
            cdf = np.arange(1, len(vals) + 1) / len(vals)
            ax.step(vals, cdf, where="post", label=label, color=color, linestyle=ls, linewidth=2)

        ax.set_xscale("log")
        ax.set_xlabel("Bytes per Commit (log scale)")
        ax.set_title(wl)
        ax.grid(True, which="both", linestyle=":", alpha=0.5)
        ax.legend(loc="lower right", fontsize=8)
        if c == 0:
            ax.set_ylabel("Empirical CDF")

    for idx in range(n, nrows * ncols):
        r, c = divmod(idx, ncols)
        axes[r][c].set_visible(False)

    fig.suptitle("Per-Commit Distribution of Logged vs. Minimum Bytes", fontsize=12, fontweight="bold")
    plt.tight_layout()
    plt.savefig(os.path.join(out_dir, "motivational_B_commit_cdf.png"), dpi=220)
    plt.close(fig)


def plot_amplification(amp_df: pd.DataFrame, out_dir: str):
    valid = amp_df.dropna(subset=["workload_bytes", "logged_bytes", "min_bytes"]).copy()
    valid = valid[(valid["workload_bytes"] > 0) & (valid["logged_bytes"] > 0) & (valid["min_bytes"] > 0)]
    if valid.empty:
        return

    order_map = {w: i for i, w in enumerate(EXPECTED_WORKLOADS)}
    valid["_ord"] = valid["workload"].map(lambda w: order_map.get(w, len(EXPECTED_WORKLOADS)))
    valid = valid.sort_values(["_ord", "workload"]).drop(columns=["_ord"])

    valid["logged_amp"] = valid["logged_bytes"] / valid["workload_bytes"]
    valid["min_amp"] = valid["min_bytes"] / valid["workload_bytes"]

    x = np.arange(len(valid))
    w = 0.36

    fig, ax = plt.subplots(figsize=(8.2, 4.8))
    b1 = ax.bar(x - w / 2, valid["logged_amp"], w, label="Logged / Workload Bytes", color="#2b5c8f")
    b2 = ax.bar(x + w / 2, valid["min_amp"], w, label="Minimum (Delta) / Workload Bytes", color="#e07a5f")

    ax.set_yscale("log")
    ax.set_xticks(x)
    ax.set_xticklabels(valid["workload"], rotation=15, ha="right")
    ax.set_ylabel("Amplification Ratio (log scale)")
    ax.set_title("Journal Amplification Relative to Workload Bytes", fontweight="bold")
    ax.grid(False)
    ax.tick_params(axis='y', which='both', left=True)
    ax.legend()

    for bars in (b1, b2):
        for bar in bars:
            h = bar.get_height()
            ax.annotate(
                f"{h:.3f}x",
                xy=(bar.get_x() + bar.get_width() / 2, h),
                xytext=(0, 3),
                textcoords="offset points",
                ha="center",
                va="bottom",
                fontsize=8,
            )

    for idx in range(len(valid)):
        top_amp = float(valid["logged_amp"].iloc[idx])
        bot_amp = float(valid["min_amp"].iloc[idx])
        ratio = top_amp / bot_amp if bot_amp > 0 else 0.0
        y_top = max(top_amp, bot_amp)
        extra_offset = 3 if str(valid["workload"].iloc[idx]).lower() == "varmail1" else 0
        ax.annotate(
            f"logged/min: {ratio:.1f}x",
            xy=(x[idx], y_top + extra_offset),
            xytext=(0, 16),
            textcoords="offset points",
            ha="center",
            va="bottom",
            fontsize=8,
            fontweight="bold",
            color="#222222",
            bbox=dict(boxstyle="round,pad=0.2", facecolor="#f8f9fa", edgecolor="#cccccc", alpha=0.9),
        )

    cur_top = ax.get_ylim()[1]
    ax.set_ylim(ax.get_ylim()[0], cur_top * 1.45)
    plt.tight_layout()
    plt.savefig(os.path.join(out_dir, "motivational_C_amplification.png"), dpi=220)
    plt.close(fig)


def plot_overhead_breakdown(summary_df: pd.DataFrame, out_dir: str):
    if summary_df.empty or "capture" not in summary_df.columns:
        return
    df = summary_df[summary_df["capture"] == 1].copy()
    if df.empty:
        return

    comp_rows = []
    for _, r in df.iterrows():
        logged = r.get("logged_bytes", 0)
        if not logged or pd.isna(logged) or logged <= 0:
            continue
        bs = r.get("blocksize", 4096)
        if pd.isna(bs) or bs <= 0:
            bs = 4096

        known_changed = r.get("known_changed_bytes", 0) if pd.notna(r.get("known_changed_bytes", 0)) else 0
        new_nonzero = r.get("new_nonzero_bytes", 0) if pd.notna(r.get("new_nonzero_bytes", 0)) else 0
        revoke_rec = r.get("revoke_record_bytes", 0) if pd.notna(r.get("revoke_record_bytes", 0)) else 0
        desc_b = r.get("desc_blocks", 0) if pd.notna(r.get("desc_blocks", 0)) else 0
        commit_b = r.get("commit_blocks", 0) if pd.notna(r.get("commit_blocks", 0)) else 0
        revoke_b = r.get("revoke_blocks", 0) if pd.notna(r.get("revoke_blocks", 0)) else 0
        meta_b = r.get("meta_blocks", 0) if pd.notna(r.get("meta_blocks", 0)) else 0

        min_payload = known_changed + new_nonzero + revoke_rec
        framing = (desc_b + commit_b + revoke_b) * bs
        meta_bytes = meta_b * bs
        partial_waste = max(0, meta_bytes - (known_changed + new_nonzero))
        other = max(0, logged - (min_payload + partial_waste + framing))
        comp_rows.append({
            "workload": canonical_workload_name(str(r["workload"])),
            "logged": logged,
            "min_payload": min_payload,
            "partial_waste": partial_waste,
            "framing": framing,
            "other": other,
        })

    if not comp_rows:
        return

    grouped = pd.DataFrame(comp_rows).groupby("workload", as_index=False).sum()
    grouped = grouped[grouped["logged"] > 0].copy()
    if grouped.empty:
        return

    ordered_wls = sort_workloads(grouped["workload"].tolist())
    cdf = grouped.set_index("workload").loc[ordered_wls].reset_index()

    cats = [
        ("Minimum Delta Payload", "min_payload", "#2a9d8f"),
        ("Partial-Block Waste", "partial_waste", "#e76f51"),
        ("Descriptor / Commit / Revoke Blocks", "framing", "#264653"),
        ("Other Overhead", "other", "#a8dadc"),
    ]

    fig, ax = plt.subplots(figsize=(8.6, 4.8))
    x = np.arange(len(cdf))
    bottom = np.zeros(len(cdf))

    for label, col, color in cats:
        vals = 100.0 * cdf[col].to_numpy() / cdf["logged"].to_numpy()
        ax.bar(x, vals, bottom=bottom, label=label, color=color, width=0.50)
        bottom += vals

    ax.set_ylabel("Share of Logged Journal Bytes (%)")
    ax.set_ylim(0, 108)
    ax.set_title("Sources of Journal Byte Overhead (Mean Share Across Reps)", fontweight="bold")
    ax.set_xticks(x)
    ax.set_xticklabels(cdf["workload"], rotation=18, ha="right")
    ax.legend(loc="lower right", fontsize=8.5, framealpha=0.80)
    ax.grid(True, axis="y", linestyle=":", alpha=0.5)

    plt.tight_layout()
    plt.savefig(os.path.join(out_dir, "final_journal_overhead_breakdown.png"), dpi=220)
    plt.close(fig)


def plot_perturbation(summary_df: pd.DataFrame, out_dir: str):
    if summary_df.empty or "capture" not in summary_df.columns:
        return

    df = summary_df.copy()
    df["workload"] = df["workload"].map(lambda w: canonical_workload_name(str(w)))
    wall = df["wall_time_s"] if "wall_time_s" in df.columns else pd.Series(np.nan, index=df.index)
    tot = df["total_time_s"] if "total_time_s" in df.columns else pd.Series(np.nan, index=df.index)
    df["runtime_s"] = wall.fillna(tot)

    df = df.dropna(subset=["runtime_s"])
    if df.empty:
        return

    grouped = df.groupby(["workload", "capture"], as_index=False).agg(
        runtime_s=("runtime_s", "mean"),
    )
    paired = grouped.groupby("workload")["capture"].nunique()
    wls = sort_workloads(paired[paired == 2].index.tolist())
    if not wls:
        return

    sub = grouped[grouped["workload"].isin(wls)]
    piv_t = sub.pivot(index="workload", columns="capture", values="runtime_s").loc[wls]

    fig, ax = plt.subplots(figsize=(7.6, 4.4))
    x = np.arange(len(wls))
    w = 0.35

    ax.bar(x - w / 2, piv_t[0], w, label="delta_stats = 0", color="#6c757d")
    ax.bar(x + w / 2, piv_t[1], w, label="delta_stats = 1", color="#1d3557")

    min_t = float(piv_t.to_numpy().min())
    max_t = float(piv_t.to_numpy().max())
    span = max(max_t - min_t, 0.05 * max(max_t, 1.0))
    y_lo = max(0.0, min_t - 0.35 * span)
    y_hi = max_t + 0.30 * span
    ax.set_ylim(y_lo, y_hi)

    ax.set_xticks(x)
    ax.set_xticklabels(wls, rotation=15, ha="right")
    ax.set_ylabel("Runtime (s)")
    ax.set_title("Runtime Perturbation (delta_stats = 1 vs 0)", fontweight="bold")
    ax.legend()
    ax.grid(True, axis="y", linestyle=":", alpha=0.5)

    for idx in range(len(wls)):
        t0 = float(piv_t[0].iloc[idx])
        t1 = float(piv_t[1].iloc[idx])
        rel = 100.0 * (t1 - t0) / t0 if t0 > 0 else 0.0
        ax.annotate(f"{t0:.2f}s", xy=(x[idx] - w / 2, t0), xytext=(0, 3), textcoords="offset points", ha="center", va="bottom", fontsize=7.5)
        ax.annotate(f"{t1:.2f}s ({rel:+.1f}%)", xy=(x[idx] + w / 2, t1), xytext=(0, 3), textcoords="offset points", ha="center", va="bottom", fontsize=7.5)

    plt.tight_layout()
    plt.savefig(os.path.join(out_dir, "final_perturbation_delta_stats.png"), dpi=220)
    plt.close(fig)


def plot_dumbbell_needed_vs_logged(
    commit_dfs: dict,
    write_stats: dict,
    summary_df: pd.DataFrame,
    out_dir: str,
):
    wls = sort_workloads(
        set(commit_dfs.keys())
        | (set(summary_df["workload"].dropna().unique()) if not summary_df.empty and "workload" in summary_df else set())
    )
    if not wls:
        return

    rows = []
    for wl in wls:
        min_b = None
        logged_b = None
        ref_b = None
        ref_label = None
        unit_desc = "per commit"

        if not summary_df.empty:
            sub = summary_df[summary_df["workload"] == wl]
            cap1 = sub[sub["capture"] == 1] if "capture" in sub.columns else pd.DataFrame()
            chosen = cap1 if not cap1.empty else sub

            if not chosen.empty:
                c_row = chosen.iloc[0]
                tot_logged = chosen["logged_bytes"].dropna().mean() if "logged_bytes" in chosen else np.nan
                tot_needed = (
                    chosen["min_lower_bound_bytes"].dropna().mean()
                    if "min_lower_bound_bytes" in chosen and chosen["min_lower_bound_bytes"].notna().any()
                    else (chosen["needed_bytes"].dropna().mean() if "needed_bytes" in chosen else np.nan)
                )

                if wl.startswith("fsync") and pd.notna(tot_logged) and pd.notna(tot_needed):
                    num_files = None
                    if "fsyncs_issued" in c_row and pd.notna(c_row["fsyncs_issued"]) and c_row["fsyncs_issued"] > 0:
                        m_f = re.search(r"f=(\d+)", wl)
                        freq = int(m_f.group(1)) if m_f else 1
                        eff_freq = freq // np.gcd(freq, 2)
                        num_files = (c_row["fsyncs_issued"] / 2.0) * eff_freq
                    elif "num_files" in c_row and pd.notna(c_row["num_files"]) and c_row["num_files"] > 0:
                        num_files = c_row["num_files"] / 2.0

                    if num_files and num_files > 0:
                        min_b = float(tot_needed) / float(num_files)
                        logged_b = float(tot_logged) / float(num_files)
                        unit_desc = "per file"
                        if "file_size_bytes" in c_row and pd.notna(c_row["file_size_bytes"]) and c_row["file_size_bytes"] > 0:
                            ref_b = float(c_row["file_size_bytes"])
                            ref_label = f"the file itself: {format_bytes_short(ref_b)}"

                if (min_b is None or logged_b is None) and pd.notna(tot_logged) and pd.notna(tot_needed):
                    tx = chosen["transactions"].dropna().mean() if "transactions" in chosen else np.nan
                    if pd.notna(tx) and tx > 0:
                        min_b = float(tot_needed) / float(tx)
                        logged_b = float(tot_logged) / float(tx)
                        unit_desc = "per commit"
                        if wl in write_stats and write_stats[wl]:
                            avg_wr = float(np.mean([x["workload_bytes"] for x in write_stats[wl]]))
                            if avg_wr > 0:
                                ref_b = avg_wr / float(tx)
                                ref_label = f"workload write / commit: {format_bytes_short(ref_b)}"

        if (min_b is None or logged_b is None) and wl in commit_dfs and not commit_dfs[wl].empty:
            cdf = commit_dfs[wl]
            min_b = float(cdf["needed"].mean())
            logged_b = float(cdf["logged"].mean())
            unit_desc = "per commit"
            if wl in write_stats and write_stats[wl] and len(cdf) > 0:
                avg_wr = float(np.mean([x["workload_bytes"] for x in write_stats[wl]]))
                if avg_wr > 0:
                    ref_b = avg_wr / float(len(cdf))
                    ref_label = f"workload write / commit: {format_bytes_short(ref_b)}"

        if min_b is not None and logged_b is not None and min_b > 0 and logged_b > 0:
            rows.append({
                "workload": wl,
                "min_b": min_b,
                "logged_b": logged_b,
                "ref_b": ref_b,
                "ref_label": ref_label,
                "unit_desc": unit_desc,
            })

    if not rows:
        return

    fig, ax = plt.subplots(figsize=(9.2, max(3.2, 0.95 * len(rows) + 1.2)))
    fig.patch.set_facecolor("#f7f9fa")
    ax.set_facecolor("#f7f9fa")

    all_vals = []
    for idx, row in enumerate(rows):
        y = len(rows) - 1 - idx
        min_b = row["min_b"]
        logged_b = row["logged_b"]
        all_vals.extend([min_b, logged_b])

        ax.plot([min_b, logged_b], [y, y], color="#9fb0c0", linewidth=2.2, zorder=2)
        ax.scatter(
            [min_b], [y], color="#d9381e", s=95, zorder=4,
            label="Minimum (delta) bytes" if idx == 0 else None,
        )
        ax.scatter(
            [logged_b], [y], color="#2b5c9e", s=95, zorder=4,
            label="Logged journal bytes" if idx == 0 else None,
        )
        ax.annotate(
            format_bytes_short(min_b),
            xy=(min_b, y),
            xytext=(0, 9),
            textcoords="offset points",
            ha="center",
            va="bottom",
            fontsize=9.5,
            fontweight="bold",
            color="#1f2933",
        )
        ax.annotate(
            format_bytes_short(logged_b),
            xy=(logged_b, y),
            xytext=(8, 0),
            textcoords="offset points",
            ha="left",
            va="center",
            fontsize=9.5,
            fontweight="bold",
            color="#1f2933",
        )

    ax.set_xscale("log")
    lo = 10 ** np.floor(np.log10(min(all_vals) * 0.5))
    hi = 10 ** np.ceil(np.log10(max(all_vals) * 3.0))
    ax.set_xlim(lo, hi)
    ax.set_ylim(-0.6, len(rows) - 0.3)

    ax.xaxis.set_major_locator(ticker.LogLocator(base=10.0, numticks=8))
    ax.xaxis.set_major_formatter(ticker.FuncFormatter(lambda val, _: format_bytes_short(val)))
    ax.xaxis.set_minor_formatter(ticker.NullFormatter())
    ax.tick_params(axis="x", colors="#52606d", labelsize=9.5, length=0)

    y_positions = [len(rows) - 1 - i for i in range(len(rows))]
    y_labels = [f"{r['workload']}\n({r['unit_desc']})" for r in rows]
    ax.set_yticks(y_positions)
    ax.set_yticklabels(y_labels, fontsize=10, fontweight="bold", color="#1f2933")
    ax.tick_params(axis="y", length=0, pad=10)

    for spine in ax.spines.values():
        spine.set_visible(False)
    ax.grid(True, axis="x", which="major", color="#dce3ea", linewidth=0.9, zorder=1)
    ax.set_title("Minimum (Delta) vs. Logged Journal Bytes Across Workloads", fontweight="bold", pad=12, color="#1f2933")
    ax.legend(loc="lower right", frameon=False, fontsize=9, ncol=2)

    plt.tight_layout()
    plt.savefig(os.path.join(out_dir, "dumbbell_all_workloads.png"), dpi=220, facecolor=fig.get_facecolor())
    plt.close(fig)


def build_summary_table(commit_dfs: dict, write_stats: dict, summary_df: pd.DataFrame, out_dir: str) -> pd.DataFrame:
    wls = sort_workloads(
        set(commit_dfs.keys())
        | (set(summary_df["workload"].dropna().unique()) if not summary_df.empty and "workload" in summary_df else set())
    )
    rows = []

    for wl in wls:
        row = {"workload": wl}
        if wl in commit_dfs:
            cdf = commit_dfs[wl]
            row["commits"] = len(cdf)
            row["trace_logged_bytes"] = int(cdf["logged"].sum())
            row["trace_needed_bytes"] = int(cdf["needed"].sum())

        if not summary_df.empty:
            sub = summary_df[summary_df["workload"] == wl]
            cap1 = sub[sub["capture"] == 1] if "capture" in sub.columns else pd.DataFrame()
            chosen = cap1.iloc[0] if not cap1.empty else (sub.iloc[0] if not sub.empty else None)
            if chosen is not None:
                for col in [
                    "transactions", "fsyncs_issued", "logged_bytes", "needed_bytes",
                    "min_lower_bound_bytes", "inferred_workload_bytes",
                ]:
                    if col in chosen and pd.notna(chosen[col]):
                        row[col] = int(chosen[col])
                if "fsyncs_issued" in row and "transactions" in row and row["transactions"] > 0:
                    row["fsyncs_per_commit"] = round(row["fsyncs_issued"] / row["transactions"], 3)

        if wl in write_stats:
            row["workload_bytes"] = int(np.mean([x["workload_bytes"] for x in write_stats[wl]]))
        elif "inferred_workload_bytes" in row:
            row["workload_bytes"] = row["inferred_workload_bytes"]

        logged_val = row.get("logged_bytes")
        if logged_val is None or pd.isna(logged_val):
            logged_val = row.get("trace_logged_bytes")
        row["logged_bytes"] = logged_val

        min_val = row.get("min_lower_bound_bytes")
        if min_val is None or pd.isna(min_val):
            min_val = row.get("needed_bytes")
        if min_val is None or pd.isna(min_val):
            min_val = row.get("trace_needed_bytes")
        row["min_bytes"] = min_val

        if row.get("workload_bytes") and row.get("logged_bytes"):
            row["logged_over_workload"] = round(row["logged_bytes"] / row["workload_bytes"], 4)
        if row.get("workload_bytes") and row.get("min_bytes"):
            row["min_over_workload"] = round(row["min_bytes"] / row["workload_bytes"], 4)

        rows.append(row)

    out_df = pd.DataFrame(rows)
    out_df.to_csv(os.path.join(out_dir, "summary_metrics.csv"), index=False)
    return out_df


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--results-dir", default="results")
    parser.add_argument("--out-dir", default="results/figures")
    args = parser.parse_args()

    os.makedirs(args.out_dir, exist_ok=True)
    commit_dfs, write_stats, summary_df = load_data(args.results_dir)
    amp_df = build_summary_table(commit_dfs, write_stats, summary_df, args.out_dir)

    plot_commit_cdf(commit_dfs, args.out_dir)
    plot_amplification(amp_df, args.out_dir)
    plot_overhead_breakdown(summary_df, args.out_dir)
    plot_perturbation(summary_df, args.out_dir)
    plot_dumbbell_needed_vs_logged(commit_dfs, write_stats, summary_df, args.out_dir)
    print(f"Done. Outputs written to: {args.out_dir}")


if __name__ == "__main__":
    main()