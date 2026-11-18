# Part 2 — jbd2 statistics, correctness and perturbation

## Kernel and test environment

The November 18 evaluation used Ubuntu 26.04 on VMware with 12 vCPUs, an AMD Ryzen 9 8940HX and 11 GiB of RAM. The running kernel's GNU build ID `af150a1b8b763ba6528a0c4a6482211384d09499` matches the local `vmlinux`. Its installed image, System.map and configuration match the local artifacts byte for byte. The three stable patch IDs match the commits above the exact Linux 7.1 base. The build is `7.1.0-aos+`, `#3 SMP PREEMPT_DYNAMIC Tue Nov 17 18:13:03 CET 2026`. [Kernel and hardware evidence](../results/part2-validation-20261118/environment/identity.txt)

| Role | Kernel source commit |
| --- | --- |
| Vanilla | `8cd9520d35a6c38db6567e97dd93b1f11f185dc6` |
| Patch 1 | `b94efbe93f84b3143ec29061380fef08dfda3897` |
| Patch 2 | `fefd118e76bb629f0c4bf017d2cf9759233e3d20` |
| Patch 3 (final) | `977c73642069eaafb21a2b12bc5a5b7b43461a59` |

The test layout is `/dev/sdb1` (8:17, 4 GiB ext4), `/dev/sdb2` (8:18, 4 GiB scratch) and `/dev/sdb3` (8:19, 12 GiB log writes), all unmounted during the inventory. The root filesystem is on `/dev/sda2` (8:2), with swap provided by a file on the root filesystem. The preflight rejected the three tested system device names and accepted the test partitions at the topology layer. Direct superblock and tracefs access require authentication in the VM. The filesystem workload uses `data=ordered` with fast commit disabled. [Device and permission evidence](../results/part2-validation-20261118/environment/privileged-preflight.txt) · [xfstests configuration](../config/xfstests.local.config)

## Validation matrix

PASS refers to the scope named in each cell. All entries with BLOCKED or NOT RUN have zero new workload runs. The patch 3 historical evidence is itemized below.

| Build | jbd2 runtime checks | xfstests | CrashMonkey | Perturbation | Code review and compilation |
| --- | --- | --- | --- | --- | --- |
| Vanilla | NOT RUN, exact boot provenance pending | NOT RUN | NOT RUN | NOT RUN, prior files lack a matched timing setup | PASS, [base build](../results/part2-validation-20261118/kernel/stage-0-build.log) |
| Patch 1 | NOT RUN, boot image unavailable | NOT RUN | NOT RUN | NOT RUN | PASS, [review](#patch-review) and [targeted build](../results/part2-validation-20261118/kernel/stage-1-build.log) |
| Patch 2 | NOT RUN, boot image unavailable | NOT RUN | NOT RUN | NOT RUN | PASS, [review](#patch-review) and [targeted build](../results/part2-validation-20261118/kernel/stage-2-build.log) |
| Patch 3 | BLOCKED, [fresh trace and mixed check](../results/part2-validation-20261118/environment/privileged-preflight.txt). Historical transaction counts agreed | BLOCKED, [build passed](../results/part2-validation-20261118/xfstests/build-state.txt), suite needs sudo | BLOCKED, [module build failed](../results/part2-validation-20261118/crashmonkey/module-access-ok.log) before replay | PASS for the [two historical frequency-1 batches](part2-evidence.generated.md#recorded-timing-runs). Frequencies 3 and 5 BLOCKED | PASS, [review](#patch-review) and targeted builds [enabled](../results/part2-validation-20261118/kernel/on-build.log) and [disabled](../results/part2-validation-20261118/kernel/off-build.log) |

## Journal instrumentation

The historical smoke workload used `N=200`, yielding 100 files and 200 fsync calls. The logged patch 3 sample had 200 transactions, 786 metadata blocks with known pre-images, 200 descriptor blocks and 200 commit blocks. It recorded 9,630 changed bytes in those metadata blocks. New, missing, frozen, and revoked paths had zero hits in this sample. The total `(786 + 200 + 200) × 4096` matches 4,857,856 logged bytes. [Raw counters](../results/fsync_stats_smoke.txt)

The historical count comparisons showed 200 standard jbd2 events and 200 additional /proc transactions on the earlier whole-disk filesystem and on the later partition. The former trace uses `8:16`; the partition requires `(8 << 20) | 17 = 8388625`. The old partition summary contains duplicate rounded-sum rows, so it supports the transaction-count observation only. The updated runner takes both /proc snapshots inside the attachment window, checks the workload's effective fsync count, and requires a nonempty consecutive TID sequence as well as matching counts. It traces standard commit start/end and uses the custom event when tracefs exposes it. Standard event durations use jiffies. /proc handle and block averages are cumulative integer divisions, so reconstructed totals are approximate. [Whole-disk summary](../results/correctness/smoke_crosscheck.summary.txt) · [Partition trace](../results/correctness/patched_crosscheck.trace.txt) · [Partition summary](../results/correctness/patched_crosscheck.summary.txt)

The handoff records a separate latency trace with 201 starts, finishes and matches, mostly 256–512 µs. The retained benchmark file provides /proc counters. The raw latency histogram for the handoff claim was unavailable for verification. The new bpftrace dry-runs ended before probe compilation because tracefs rejected access. [Retained latency benchmark](../results/fsync_latency_smoke.txt) · [Dry-run diagnostics](../results/part2-validation-20261118/environment/privileged-preflight.txt)

| Path or invariant | Historical team build | Historical team debug build |
| --- | ---: | ---: |
| Matching `jbd2_run_stats` and `jbd2_delta_commit` block totals by TID | 859 transactions, OK | 889 transactions, OK |
| Metadata classification | 7,324 = 7,182 + 142 + 0 | 9,660 = 9,120 + 540 + 0 |
| Frozen post-images | 55 | 227 |
| Revoke records / record bytes | 537 / 4,296 | 535 / 4,280 |
| Missing pre-image / allocation failure | 0 / 0 | 0 / 0 |
| dmesg, lockdep and kmemleak | dmesg OK, kmemleak unavailable | dmesg, lockdep and kmemleak reported OK |

The team logs cover new blocks, frozen images and revoke records. Their build suffixes and repository provenance identify them as earlier series tests. The current host build excludes lockdep, KASAN, kmemleak and fault injection. Missing-preimage fallback, injected allocation failure, abort/recovery, and explicit byte-by-byte comparison with independently captured images remain **NOT COVERED**. The updated mixed test uses an isolated tracefs instance, filters by device, checks each TID and retains dmesg without clearing it. [Team main log](../results/test-delta_patched-series.txt) · [Team debug log](../results/test-delta_patched-series-debug.txt) · [Updated test](../scripts/test-delta.sh)

## Filesystem correctness

**xfstests.** Built commit `d07dca72d2455f4ba8c660ad4c008541ccccb707` with GNU md5sum available as `gnumd5sum`. The build produced `fsstress`, `fsx` and `replay-log`. The `generic/455` and `generic/482` cases both require `log-writes` and `thin-pool`. Their thin-volume workloads start from 200 MiB before scaling. Both modules are installed for this kernel. Runtime module availability, suite outcomes and per-test skips await authenticated execution. The capacity inventory identifies 6, 9, 10 and 16 GiB prerequisites that exceed the applicable test volume. The quick group should retain its native skips. No baseline failure or regression can be classified yet. [Build](../results/part2-validation-20261118/xfstests/build-attempt5.log) · [Capacity and skip prerequisites](../results/part2-validation-20261118/xfstests/capacity.reasons)

**CrashMonkey.** Built `c_harness` and `j-lang1.so` through `j-lang3.so` from upstream `27ca57f8cf2760d5d4855e03b8d01f8e5de1628c` using the recorded userspace compatibility changes. The upstream module invocation failed to find its sources under current Kbuild. A separate `Kbuild` with the sources in the module directory reached real compilation, and a targeted `access_ok` update removed its argument-count errors. Compilation still fails on obsolete bio fields, `page->index`, device-open APIs and the removed request-queue callback. A safe port needs a modern block-device implementation for COW and write interception with explicit flush/FUA and discard ordering semantics. Zero modules were loaded and zero crash-point checkers ran. The xfstests log-writes cases provide complementary replay evidence when executed. [Upstream and artifact hashes](../results/part2-validation-20261118/crashmonkey/build-state.txt) · [Module diagnostics](../results/part2-validation-20261118/crashmonkey/module-access-ok.log) · [Userspace patch](../scripts/compat/crashmonkey-seq1-xattr.patch)

## Perturbation

Two existing five-repeat patch 3 batches on this VMware build used `N=2000`, 4096 B, frequency 1 and 2,000 actual fsync calls per run. The old runner measured end-to-end elapsed and CPU time, including mount, cache drop and sync. The last /proc commit value is an exponentially weighted moving average of commit durations. The new method times the benchmark process alone, keeps setup and sync outside the measurement window and validates the effective fsync count. With the benchmark's double increment, expected counts at frequencies 1, 3 and 5 are 2,000, 668 and 400, respectively.

| Historical metric | 12:30:44 UTC median [min, max] | 12:31:50 UTC median [min, max] |
| --- | ---: | ---: |
| Wall time (s) | 1.830 [1.600, 2.490] | 1.830 [1.680, 2.070] |
| Fsync calls per wall second | 1092.896 [803.213, 1250.000] | 1092.896 [966.184, 1190.476] |
| User CPU (s) | 0.050 [0.040, 0.060] | 0.060 [0.050, 0.070] |
| System CPU (s) | 0.380 [0.330, 1.160] | 0.380 [0.360, 0.470] |
| Final jbd2 commit EWMA (µs) | 375 [332, 444] | 438 [420, 817] |

Each run in the second batch took 7,993 pre-image copies at 4,096 B each, or 32,739,328 B of **cumulative copied payload**. DWARF shows a 136 B `journal_head` in the final build, with two snapshot pointers and a flag word. Peak live kernel allocation was **not measured**. A follow-up should pair pre-image allocation/free events, including temporary allocations lost to races, and track live bytes per journal throughout the workload. GNU time RSS measures process memory, and the historical SUnreclaim delta measures machine-wide slab fluctuations. [First CSV](../results/perturbation/patched/20261118T123044Z_n2000_s4096_f1.runs.csv) · [Second CSV](../results/perturbation/patched/20261118T123150Z_n2000_s4096_f1.runs.csv) · [Raw allocation counters](../results/perturbation/patched/20261118T123150Z_n2000_s4096_f1_run1.benchmark.txt) · [Structure layout](../results/part2-validation-20261118/kernel/journal-head-layout.txt)

The earlier VMware “vanilla” sample shares the build version of `/boot/vmlinuz-7.1.0-aos+.old` (build #2, distinct GNU build ID). Its source commit has no matching build record, it used the old whole-disk filesystem, and it has no matched repeated wall timing. The other vanilla sample uses different hardware. Vanilla-to-patched deltas are unavailable for wall time, throughput, CPU and latency. [VMware baseline candidate](../results/fsync_vanilla_n2000_f1.txt) · [Separate machine run](../results/fsync_vanilla_n2000_f1_run2.txt)

## Patch review

- **Patch 1.** Metadata and frozen counts are collected at image selection in `jbd2_journal_write_metadata_buffer()`. Descriptor allocation, tag emission, commit blocks, and individual revoke records have separate counters. Revoke payload size is taken after the existing 4- or 8-byte store in `write_one_revoke_record()`. The hooks leave the existing tag, checksum, descriptor, ordering and replay code paths in place. On IO failure or journal abort, allocated or prepared records can enter counters before durable commit. Treat `logged_bytes` as journal accounting for the normal path and require separate error-path tests before interpreting it as durable traffic.
- **Patch 2.** `do_get_write_access()` takes the pre-image before publishing current or next transaction ownership. Allocation drops the buffer/state locks and retries with ownership revalidation. Journal-head locking serializes snapshot publication. The existing RCU fast path observes the published transaction and uses the prior barrier/revalidation. `get_create_access()` marks blind writes and the metric compares their post-images with zeroes. Refile transfers next ownership and its pre-image together. Unfile and final release clean up both slots, including paths where no image is logged. Allocation failure is a best-effort instrumentation miss with full-block charging and the original write-access result.
- **Patch 3.** The diff uses the frozen copy when available and otherwise the protected live image after the frozen trigger. It runs before escape encoding. Word reads rely on aligned metadata blocks and power-of-two sizes. The tracepoint assignment consumes scalar fields synchronously while the transaction or buffer remains live, and exposes counters and offsets. No image pointer is stored in a trace record. Journal totals use `u64` under `j_history_lock`; reset and the independent atomic copy counters lack a single transaction boundary. Quiesce the journal before reset and treat proc snapshots during active commits accordingly.
- **Remaining validation.** Run fault injection on an isolated debug kernel to cover failed allocations, aborts and cleanup. Revoke records establish coverage of missing post-images at the accounting level. Matching TIDs and counts establish transaction-accounting agreement. Independent byte-image checks and crash recovery tests are still needed for end-to-end correctness.

[Patch 1](../patches/0001-jbd2-add-journal-byte-delta-statistics-infrastructur.patch) · [Patch 2](../patches/0002-jbd2-measure-the-changed-bytes-of-journaled-metadata.patch) · [Patch 3](../patches/0003-jbd2-add-byte-delta-tracepoints.patch) · [Group design](design.md)

## Paragraph for the group report

In a 200-transaction smoke test, 9,630 of 3,219,456 metadata-image bytes differed from the captured pre-images, a byte sparsity ratio of 0.299%. Including descriptor and commit blocks gives 9,630 changed bytes per 4,857,856 bytes logged, or 0.198%. A delta-based journal could potentially encode fewer bytes, subject to offset and record encoding, reconstruction, atomicity, and replay costs. The evaluated instrumentation continues to write full images. Its measured perturbation will require paired wall time, throughput, CPU and commit latency data from the same VM and disk configuration.

The existing traces and targeted builds support the accounting design on the tested paths. Filesystem-wide crash correctness and performance overhead remain conditional on the pending runs. [Execution log and restart procedure](part2-execution-log.md)
