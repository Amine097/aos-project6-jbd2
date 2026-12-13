# Per-commit journal statistics over X fsyncs

The TAs' key measure (18 Nov sync): for X fsyncs, the number of real jbd2 commits, and per commit the
logged bytes vs the minimum (delta) bytes vs the workload bytes. Patched kernel (3 patches,
`delta_stats=1`), ext4 `data=ordered` without `fast_commit`, fresh `scripts/mkdisk.sh` before every run.

- **logged** = (metadata + descriptor + revoke + commit blocks) × 4096, per commit.
- **needed** = changed bytes of known blocks + non-zero bytes of new blocks + revoke record bytes, per commit.
- **workload** = bytes the application asks to write: N × 4096 for fsync_bm; for varmail, the sum of the
  `write`/`pwrite64` counts of the `filebench` processes (`bench/trace-commits.sh -w filebench`). Only the
  total is traced, so the per-commit value is a mean.
- **fsyncs**: fsync_bm prints them; for varmail, the sum of the `fsyncfile2` and `fsyncfile3` ops in the
  filebench report.

Commit lines come from the `jbd2_delta_commit` tracepoint and include the mount commit and the final one at
unmount, which is why there are 1–3 more commits than `transactions` in the `/proc/fs/jbd2/<dev>/delta` file of
the same run.

| Run | How it was produced |
|---|---|
| `fsync_f{1,10,100}_patched.*` | fsync_bm corrected (Part 3), N = 2000 × f files of 4 KiB, 4000 fsyncs; bpftrace one-liner of Part 3; vng 20 vCPUs, 2 GiB; 4 Dec |
| `../varmail{1,10}_patched_2cpu_rep{1..5}.*` | artifact `varmail_1.f` / `varmail_10.f` (10,000 files, 60 s), `bench/run_varmail.sh` (Part 3) under `bench/trace-commits.sh`; vng 2 vCPUs, 2 GiB; 13 Dec |

Caveat for varmail: `run_varmail.sh` mounts and then runs filebench, which first pre-allocates its 10,000-file
fileset. The commits, the delta counters and the write bytes therefore all cover the pre-allocation phase plus
the 60 s run. The three are measured over the same interval, so their ratios are consistent, but
`logged/workload` and `needed/workload` are not those of the 60 s run alone.

Reproduce:

```sh
scripts/commit-stats.py --md fsync_f1:results/commits/fsync_f1_patched.commits.log:4000:8192000 \
    varmail10_r1:results/varmail10_patched_2cpu_rep1.commits.log:5318 ...
```

## Results

| workload | fsyncs | commits | fsyncs/commit | logged/commit p10 p50 p90 max | needed/commit p10 p50 p90 max | workload/commit (mean) | logged total | needed total | workload total | logged/needed | logged/workload | needed/workload | min logged/needed per commit |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| fsync_f1 | 4000 | 4001 | 1.00 | 20.5 KB / 24.6 KB / 28.7 KB / 41.0 KB | 24 B / 71 B / 83 B / 7.9 KB | 2.0 KB | 98.4 MB | 268.4 KB | 8.2 MB | 367x | 12.01 | 0.0328 | 5.2x |
| fsync_f10 | 4000 | 4002 | 1.00 | 20.5 KB / 28.7 KB / 69.6 KB / 5.2 MB | 24 B / 117 B / 660 B / 200.5 KB | 20.5 KB | 171.0 MB | 2.2 MB | 81.9 MB | 78x | 2.09 | 0.0267 | 5.0x |
| fsync_f100 | 4000 | 4002 | 1.00 | 20.5 KB / 143.4 KB / 446.5 KB / 8.2 MB | 24 B / 5.9 KB / 13.1 KB / 347.8 KB | 204.7 KB | 908.7 MB | 21.2 MB | 819.2 MB | 43x | 1.11 | 0.0258 | 4.9x |
| varmail1_r1 | 5895 | 5898 | 1.00 | 20.5 KB / 36.9 KB / 45.1 KB / 2.3 MB | 33 B / 68 B / 102 B / 510.4 KB | 30.3 KB | 196.7 MB | 948.2 KB | 178.4 MB | 207x | 1.10 | 0.0053 | 4.5x |
| varmail1_r2 | 9505 | 9508 | 1.00 | 20.5 KB / 36.9 KB / 45.1 KB / 2.3 MB | 33 B / 57 B / 102 B / 507.7 KB | 21.9 KB | 313.4 MB | 1.2 MB | 208.7 MB | 261x | 1.50 | 0.0058 | 4.5x |
| varmail1_r3 | 8225 | 8228 | 1.00 | 20.5 KB / 36.9 KB / 45.1 KB / 2.3 MB | 33 B / 63 B / 102 B / 504.6 KB | 24.1 KB | 271.0 MB | 1.1 MB | 198.1 MB | 245x | 1.37 | 0.0056 | 4.5x |
| varmail1_r4 | 6615 | 6618 | 1.00 | 20.5 KB / 36.9 KB / 45.1 KB / 2.3 MB | 33 B / 58 B / 102 B / 507.7 KB | 27.9 KB | 219.6 MB | 1.0 MB | 184.5 MB | 218x | 1.19 | 0.0055 | 4.5x |
| varmail1_r5 | 8637 | 8640 | 1.00 | 20.5 KB / 36.9 KB / 45.1 KB / 2.3 MB | 33 B / 63 B / 102 B / 508.0 KB | 23.3 KB | 284.2 MB | 1.1 MB | 201.4 MB | 253x | 1.41 | 0.0056 | 4.5x |
| varmail10_r1 | 5318 | 1068 | 4.98 | 24.6 KB / 49.2 KB / 147.5 KB / 2.3 MB | 57 B / 215 B / 645 B / 520.6 KB | 162.1 KB | 84.8 MB | 875.3 KB | 173.1 MB | 97x | 0.49 | 0.0051 | 4.4x |
| varmail10_r2 | 2689 | 543 | 4.95 | 57.3 KB / 86.0 KB / 94.2 KB / 2.3 MB | 178 B / 313 B / 372 B / 512.4 KB | 279.0 KB | 47.4 MB | 754.0 KB | 151.5 MB | 63x | 0.31 | 0.0050 | 4.5x |
| varmail10_r3 | 2193 | 441 | 4.97 | 20.5 KB / 81.9 KB / 135.2 KB / 2.3 MB | 34 B / 344 B / 588 B / 515.4 KB | 334.4 KB | 37.7 MB | 728.8 KB | 147.5 MB | 52x | 0.26 | 0.0049 | 4.5x |
| varmail10_r4 | 4960 | 997 | 4.97 | 24.6 KB / 81.9 KB / 114.7 KB / 2.3 MB | 65 B / 301 B / 463 B / 507.4 KB | 170.5 KB | 81.3 MB | 849.9 KB | 170.0 MB | 96x | 0.48 | 0.0050 | 4.5x |
| varmail10_r5 | 7905 | 1588 | 4.98 | 24.6 KB / 77.8 KB / 131.1 KB / 2.3 MB | 52 B / 304 B / 615 B / 505.2 KB | 122.1 KB | 123.0 MB | 1.0 MB | 193.9 MB | 120x | 0.63 | 0.0053 | 4.5x |

## Reading

- **fsync_bm**: every fsync is its own commit at all three frequencies (1.00 fsync per commit). A commit always
  logs at least 5 blocks (descriptor, metadata, commit: 20 KiB), while the median commit needs 71 B (f = 1) to
  5.9 KB (f = 100). Over the run, the journal writes 43× to 367× the minimum.
- **varmail, 1 thread**: one commit per fsync too, median 57–68 B needed vs ≥ 20 KiB logged; 207–261× overall.
- **varmail, 10 threads** (on 2 vCPUs): jbd2 batches about 5 fsyncs per commit, and the commits are larger
  (median 215–344 B needed), so the journal writes less per fsync: 52–120× overall.
- **Minimum ratio**: no commit, in any run, logs less than 4.4× what it needs.
- The `max` column is the first commits after mkfs (pre-allocation, first group descriptor and bitmap
  updates), not the steady state.
- Throughput varies a lot between varmail runs on this host (2,193 to 7,905 fsyncs in 60 s at 10 threads);
  the per-commit shape (fsyncs/commit, needed per commit, minimum ratio) is stable across runs.

## Kernel compilation

`bench/run_kcompile.sh`: untar linux-5.15.144, defconfig, `make -j8` (two toolchain fixes, see the script header), vng 8 vCPUs, 6 GiB, fresh 8 GiB fs per run, 13 Dec. fsyncs are not counted (the build issues almost none: commits come from the 5 s commit timer and from memory pressure). Workload bytes = `du -sb` of the tree after the build (sources + objects). The `wall_s` of run 3 (5712 s) is wrong: the guest clock jumped during the run, which took about 3 min like runs 1 and 2; the byte counts are not affected.

| workload | fsyncs | commits | fsyncs/commit | logged/commit p10 p50 p90 max | needed/commit p10 p50 p90 max | workload/commit (mean) | logged total | needed total | workload total | logged/needed | logged/workload | needed/workload | min logged/needed per commit |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| kcompile_r1 | - | 40 | - | 434.2 KB / 806.9 KB / 11.0 MB / 16.5 MB | 16.8 KB / 29.5 KB / 818.5 KB / 2.1 MB | 42.1 MB | 100.8 MB | 6.9 MB | 1.7 GB | 15x | 0.06 | 0.0041 | 7.9x |
| kcompile_r2 | - | 41 | - | 413.7 KB / 794.6 KB / 10.8 MB / 16.2 MB | 16.7 KB / 29.1 KB / 449.5 KB / 2.1 MB | 41.0 MB | 101.4 MB | 6.9 MB | 1.7 GB | 15x | 0.06 | 0.0041 | 7.8x |
| kcompile_r3 | - | 43 | - | 340.0 KB / 782.3 KB / 10.7 MB / 16.1 MB | 16.8 KB / 25.6 KB / 494.2 KB / 2.1 MB | 39.1 MB | 101.1 MB | 6.9 MB | 1.7 GB | 15x | 0.06 | 0.0041 | 7.8x |

A compile commit is large (median ~800 KB logged, ~29 KB needed) and the journal still writes about 15x the minimum; no commit logs less than 7.8x what it needs. The workload itself writes 1.68 GB of data, so the journal (101 MB) is about 6 % of it, and the minimum (6.9 MB) 0.4 %.
