# Part 2 — evidence audit

Generated from files in this checkout. Each status refers to the evidence in its row.

## jbd2 /proc crosschecks

| Evidence | Kernel | BPF transactions | /proc delta | Result |
| --- | --- | --- | --- | --- |
| results/correctness/patched_crosscheck.summary.txt | 7.1.0-aos+ | 200 | 200 | HISTORICAL COUNT MATCH |
| results/correctness/smoke_crosscheck.summary.txt | 7.1.0-aos+ | 200 | 200 | HISTORICAL COUNT MATCH |

Note: `/proc/fs/jbd2/*/info` averages are cumulative and rounded; their differences are not exact per-workload sums.

## xfstests

NOT RUN / no xfstests results found.
Sudo authentication blocked execution. [Preflight](../results/part2-validation-20261118/environment/runtime-attempt.txt)

## CrashMonkey

NOT RUN / no CrashMonkey checker results found.
The kernel module build failed. [Compiler log](../results/part2-validation-20261118/crashmonkey/module-access-ok.log)

## Performance comparison

NOT COMPARABLE without a matched vanilla and patched pair.

## Recorded timing runs

- `results/perturbation/patched/20261118T123044Z_n2000_s4096_f1.runs.csv`
  - 5 repetitions, 2000 fsyncs per repetition, legacy runner, including setup and sync.

| Metric | Median [min, max] |
| --- | --- |
| Wall time (s) | 1.830 [1.600, 2.490] |
| User CPU time (s) | 0.050 [0.040, 0.060] |
| System CPU time (s) | 0.380 [0.330, 1.160] |
| Fsyncs/s | 1092.896 [803.213, 1250.000] |
| Final journal commit EWMA (µs) | 375.000 [332.000, 444.000] |

- `results/perturbation/patched/20261118T123150Z_n2000_s4096_f1.runs.csv`
  - 5 repetitions, 2000 fsyncs per repetition, legacy runner, including setup and sync.

| Metric | Median [min, max] |
| --- | --- |
| Wall time (s) | 1.830 [1.680, 2.070] |
| User CPU time (s) | 0.060 [0.050, 0.070] |
| System CPU time (s) | 0.380 [0.360, 0.470] |
| Fsyncs/s | 1092.896 [966.184, 1190.476] |
| Final journal commit EWMA (µs) | 438.000 [420.000, 817.000] |


## Final correctness conditions

- [ ] Same xfstests group and explicit exclusions executed on *clean vanilla* and each patch version.
- [ ] Every patched failure checked against baseline; new failures investigated.
- [ ] CrashMonkey workloads and checker logs reviewed on vanilla and patched; compatibility confirmed.
- [ ] Five or more performance trials for each kernel on one measurement machine, identical setup.
- [x] Code review: image lifetime, locking, transaction scoping, abort/error paths, frozen copy handling, revoke bytes.
- [ ] Boot/runtime jbd2 debug checks and any intended kmemleak/lockdep evidence recorded.

This audit does not conclude that the kernel is correct or that it is performance-neutral.
