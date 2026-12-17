# Part 2 — jbd2 statistics, correctness and perturbation

Scope follows the TA answers of the 18 Nov sync ([ta-answers.md](sync-2026-11-18/ta-answers.md)):
correctness is shown with xfstests (`quick` group, plus the log-writes replay tests
`generic/455` and `generic/482`), with "same failures as vanilla 7.1" as the criterion.
Perturbation compares the same patched kernel with capture on and off
(`/sys/module/jbd2/parameters/delta_stats` = 1 / 0) on one machine.

## Kernel and test environment

Measurement machine: Ubuntu 26.04 on VMware, 12 vCPUs (AMD Ryzen 9 8940HX), 11 GiB RAM.
[Kernel and hardware identity](../results/correctness/kernel-identity-20261118.txt)

| Role | Kernel source commit |
| --- | --- |
| Vanilla 7.1 | `8cd9520d35a6c38db6567e97dd93b1f11f185dc6` |
| Patch 1 | `b94efbe93f84b3143ec29061380fef08dfda3897` |
| Patch 2 | `fefd118e76bb629f0c4bf017d2cf9759233e3d20` |
| Patch 3 (final) | `977c73642069eaafb21a2b12bc5a5b7b43461a59` |

Disposable second disk, split by `scripts/part2-prepare-disk.sh` into TEST (`/dev/sdb1`, 4 GiB
ext4), SCRATCH (`/dev/sdb2`, 4 GiB) and LOGWRITES (`/dev/sdb3`, 12 GiB). The root filesystem
is on `/dev/sda2` and every runner refuses a device that shares storage with it
(`scripts/part2-device-safe.sh`). ext4 is mounted `data=ordered`, without `fast_commit`.
All three patches pass `checkpatch.pl` ([output](../results/correctness/checkpatch.txt)).

## jbd2 statistics

| Script | What it traces |
| --- | --- |
| `scripts/jbd2-stats.bt` | `jbd2_run_stats`: transactions, handles, blocks and logged blocks per transaction, phase times |
| `scripts/jbd2-latency.bt` | `jbd2_start_commit` → `jbd2_end_commit`: commit duration histogram |
| `scripts/jbd2-delta.bt` | `jbd2_delta_commit` (patched kernel): metadata / descriptor / revoke / commit blocks, frozen copies, changed bytes per commit |
| `scripts/jbd2-crosscheck.sh` | runs fsync_bm under `jbd2-stats.bt` and compares with `/proc/fs/jbd2/<dev>/info` |
| `scripts/test-delta.sh` | mixed workload (new blocks, frozen buffers, revokes) and accounting invariants per TID |

All take the device as `(major << 20) | minor` and run in the vng guest and in a VM.

**Cross-check with /proc.** On a 200-transaction fsync_bm run, `jbd2_run_stats` saw 200
transactions and `/proc/fs/jbd2/sdb1-8/info` advanced by 200; block and logged-block totals
agree (798 / 1,198). Handle totals differ because `/proc` only exposes rounded cumulative
averages. [Summary](../results/correctness/patched_crosscheck.summary.txt) ·
[Trace](../results/correctness/patched_crosscheck.trace.txt) ·
[Whole-disk run](../results/correctness/smoke_crosscheck.summary.txt)

**Accounting checks** (`scripts/test-delta.sh`, team builds):

| Path or invariant | Team build | Debug build (lockdep, KASAN, kmemleak) |
| --- | ---: | ---: |
| `jbd2_run_stats` and `jbd2_delta_commit` block totals match per TID | 859 transactions, OK | 889 transactions, OK |
| Metadata = known + new + no pre-image | 7,324 = 7,182 + 142 + 0 | 9,660 = 9,120 + 540 + 0 |
| Frozen post-images | 55 | 227 |
| Revoke records / bytes | 537 / 4,296 | 535 / 4,280 |
| Missing pre-image / allocation failure | 0 / 0 | 0 / 0 |
| dmesg, lockdep, kmemleak | dmesg OK | all OK |

[Team log](../results/test-delta_patched-series.txt) ·
[Debug log](../results/test-delta_patched-series-debug.txt)

The per-commit statistic asked by the TAs (for X fsyncs: real commits, and per commit logged
vs minimum vs workload bytes) is produced with Part 3 from `jbd2_delta_commit`.

## Correctness: xfstests

**Setup.** xfstests-dev `d07dca72d2455f4ba8c660ad4c008541ccccb707`, config
[`config/xfstests.local.config.example`](../config/xfstests.local.config.example)
(`FSTYP=ext4`, separate TEST and SCRATCH devices, `LOGWRITES_DEV` for the dm-log-writes tests,
`MKFS_OPTIONS="-O ^fast_commit"`, `-o data=ordered`). Runner: `scripts/run-xfstests.sh`, which
checks the devices, refuses the root disk and stores the check log, status and per-test
results under `results/correctness/xfstests/<kernel>/`.

```sh
sudo scripts/part2-prepare-disk.sh --erase-test-disk /dev/sdb    # once
sudo scripts/run-xfstests.sh -x ~/xfstests-dev -k <vanilla|patched> -g quick -y
sudo scripts/run-xfstests.sh -x ~/xfstests-dev -k <vanilla|patched> -t 'generic/455 generic/482' -y
```

**Exclusions.** No test is excluded by hand. Tests whose requirements the setup does not meet
are skipped by xfstests itself and recorded as "not run" with their reason (for example the
scratch-size requirements in [capacity-skips.txt](../results/correctness/xfstests/capacity-skips.txt)).

**Results** ([details](../results/correctness/xfstests/README.md)). `quick` + `generic/455 457 470 482`:
patched 401 executed, 4 failures; vanilla (same selection, later environment with `keyutils`) 409 executed,
10 failures. Rerunning every test whose status differs, 3 times per kernel in the same environment, gives the
same 10 failures on both kernels (fscrypt `add_key` in the guest, cgroup I/O accounting, and two 7.1
behaviours: generic/794, 805). The single difference is one generic/455 failure on patched (1 in 126 runs);
120 further runs per kernel, alternating kernels, all pass. The log-writes replay test generic/482 passes on
both. These runs were made in a vng guest (4 vCPUs, 4 GiB) on a different machine from the one described above.

## Perturbation: capture on vs off

**Method.** `bench/measure-overhead.sh` on the patched kernel, one machine. For each fsync
frequency f = 1, 10, 100 (N = 2000·f files of 4 KiB, so 4,000 fsyncs each, with the corrected
fsync_bm) and each of ≥ 5 repetitions, it runs fsync_bm once with `delta_stats=1` and once
with `delta_stats=0`, alternating which comes first. Before every run it recreates the
filesystem (`scripts/mkdisk.sh`) and drops the caches. Per run:

| Metric | Source |
| --- | --- |
| Time, throughput | fsync_bm wall time (`CLOCK_MONOTONIC`), fsyncs/s |
| CPU | user and system time of fsync_bm (GNU time) |
| Commit duration | `jbd2_start_commit` → `jbd2_end_commit` timestamps in a tracefs instance, only while fsync_bm runs; mean, p50, p99, max; also the number of real commits |
| Memory | peak growth of `MemTotal − MemAvailable` during the run (50 ms samples), plus the number of 4 KiB pre-image copies (`pre_copies`) |

```sh
sudo bench/measure-overhead.sh -d /dev/sdb1 -r 5            # reformats /dev/sdb1 before each run
python3 scripts/perturbation-summary.py results/perturbation/<stamp>/runs.csv
```

The summary gives, per frequency, the median [min, max] of each metric for capture off and on
and the change of the medians. The `journal_head` grows by two pointers and a flag word
(136 B in the final build, [layout](../results/perturbation/journal-head-layout.txt)); each
captured pre-image is one block, held at most until the buffer is logged, refiled or unfiled.

**Results** ([summary](../results/perturbation/fsync_patched_vng20cpu_r15_20261213/summary.md),
[per-run CSV](../results/perturbation/fsync_patched_vng20cpu_r15_20261213/runs.csv)). Measured on one machine,
not the VMware VM above: vng/KVM guest with 20 vCPUs (i7-13650HX) and 2 GiB, patched kernel `d41f44f4e`,
15 runs per frequency and mode. Median, with [min, max] over the 15 runs:

| f | Metric | Capture off | Capture on | Change of median |
|---:|---|---:|---:|---:|
| 1 | fsync_bm wall time (s) | 7.27 [6.41, 7.79] | 7.13 [5.34, 8.35] | -1.9 % |
| 1 | Commit duration, mean (µs) | 1,590 [1,410, 1,722] | 1,552 [1,173, 1,805] | -2.4 % |
| 10 | fsync_bm wall time (s) | 9.02 [7.27, 10.2] | 9.54 [7.36, 10.1] | +5.7 % |
| 10 | Commit duration, mean (µs) | 1,566 [1,292, 1,750] | 1,642 [1,324, 1,734] | +4.9 % |
| 100 | fsync_bm wall time (s) | 13.4 [12.5, 14.3] | 13.8 [13.0, 15.5] | +2.7 % |
| 100 | System CPU (s) | 4.11 [3.69, 4.34] | 4.21 [3.96, 5.23] | +2.4 % |
| 100 | Commit duration, mean (µs) | 1,613 [1,531, 1,727] | 1,696 [1,616, 1,836] | +5.1 % |
| 100 | Commit duration, p99 (µs) | 3,857 [3,606, 4,029] | 4,032 [3,859, 4,241] | +4.5 % |
| 100 | Peak used-memory growth (KiB) | 62,792 [43,960, 96,876] | 85,104 [71,988, 136,568] | +35.5 % |
| 100 | Pre-image copies | 0 | 215,013 | |

The number of commits is 4,000 in every run, in both modes: capture does not change how fsyncs are batched.
At f = 1 the difference is below the run-to-run spread. At f = 10 and 100 the medians move by +3 to +6 %
(time, system CPU, commit duration), still inside the min-max ranges of the other mode, so the cost is small
but not resolved more precisely at 15 runs. The clearest cost is memory: one 4 KiB pre-image per buffer that
joins a transaction (215,000 copies at f = 100, about 54 per commit), held until the buffer is logged, which
shows as tens of MiB of peak growth. A first series with 5 runs per mode
([summary](../results/perturbation/fsync_patched_vng20cpu_20261213/summary.md)) was too noisy to conclude
(f = 10 came out faster with capture on). The raw tracefs commit traces (76 MB) are not committed.

## Patch review

- **Patch 1.** Metadata and frozen counts are collected at image selection in
  `jbd2_journal_write_metadata_buffer()`. Descriptor allocation, tag emission, commit blocks
  and individual revoke records have separate counters. Revoke payload size is taken after the
  existing 4- or 8-byte store in `write_one_revoke_record()`. The hooks leave the tag,
  checksum, descriptor, ordering and replay paths unchanged. On I/O failure or journal abort,
  records prepared before the failure are already counted: `logged_bytes` is the accounting
  of the normal path, not of durable traffic after an abort.
- **Patch 2.** `do_get_write_access()` takes the pre-image before publishing current or next
  transaction ownership. Allocation drops the buffer/state locks and retries with ownership
  revalidation; journal-head locking serialises publication of the snapshot. The RCU fast path
  sees the published transaction through the existing barrier and revalidation.
  `get_create_access()` marks blind writes, whose post-image is compared with zeroes. Refile
  moves the next-transaction pre-image together with ownership; unfile and final release free
  both slots, including when nothing is logged. An allocation failure only loses precision
  (full block charged) and does not change the result of the write access.
- **Patch 3.** The diff uses the frozen copy when there is one, otherwise the protected live
  image after the frozen trigger, and runs before escape encoding. Word reads rely on aligned
  metadata blocks of power-of-two size. The tracepoint copies scalar fields while the
  transaction is live and stores no image pointer. Journal totals are `u64` under
  `j_history_lock`; reset is not atomic with respect to a running commit, so the runners reset
  before the workload and read after `sync`.
- **Not covered.** Fault injection (failed allocations, journal abort, recovery after abort)
  was not run.

[Patch 1](../patches/0001-jbd2-add-journal-byte-delta-statistics-infrastructur.patch) ·
[Patch 2](../patches/0002-jbd2-measure-the-changed-bytes-of-journaled-metadata.patch) ·
[Patch 3](../patches/0003-jbd2-add-byte-delta-tracepoints.patch) · [Design](design.md)

## Paragraph for the group report

The patch only adds copies and counters around jbd2: the journal blocks written, their order
and the replay path are unchanged, which the per-TID agreement between `jbd2_run_stats` and
`jbd2_delta_commit`, the debug build (lockdep, KASAN, kmemleak) and xfstests (`quick` and the
log-writes replay tests, same failures as vanilla 7.1) support. The cost of the capture is
measured on the same kernel with `delta_stats` on and off: time, CPU, commit duration and
memory for fsync_bm at f = 1, 10 and 100.
