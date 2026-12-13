# xfstests: vanilla 7.1 vs patched

Criterion (TA answers, 18 Nov): `quick` group, same failures as vanilla 7.1 = no regression.
Log-writes replay tests `generic/455` and `generic/482` are added because they replay the journal
after simulated crashes.

## Setup

- xfstests-dev `d07dca72d2455f4ba8c660ad4c008541ccccb707`.
- vng guest, 4 vCPUs, 4 GiB. TEST `/dev/vda`, SCRATCH `/dev/vdb`, LOGWRITES `/dev/vdc` (raw image files).
- ext4 default mkfs (no `fast_commit`), `data=ordered`.
- Patched kernel: 8cd9520d + the 3 patches (kernel commit `d41f44f4e`), `CONFIG_JBD2_DELTA_STATS=y`.
  Vanilla kernel: 8cd9520d, same `.config` without the option
  ([vanilla-kernel-check.txt](vanilla-kernel-check.txt): no `delta_stats` parameter).
  Both add the DM targets that xfstests needs ([kernel-config-fragment.txt](kernel-config-fragment.txt)).
- Selection: `-g quick` plus `generic/455 457 470 482`.
- Per-test comparison: `scripts/compare-xfstests.py A.log B.log`.

## Results

| Run | Kernel | Date | Selected | Executed | Passed | Failed | Not run |
|---|---|---|---:|---:|---:|---:|---:|
| [patched-quick](logs/patched-quick.log) | patched | 17 Nov | 691 | 401 | 397 | 4 | 290 |
| [vanilla-full](logs/vanilla-full.log) | vanilla | 4 Dec | 692 | 409 | 399 | 10 | 283 |
| [vanilla-diff3](logs/vanilla-diff3.log) | vanilla | 4 Dec | 15 ×3 | 12 | 2 | 10 | 3 |
| [patched-diff3](logs/patched-diff3.log) | patched | 4 Dec | 15 ×3 | 12 | 2 (1 in run 1) | 10 (11 in run 1) | 3 |
| [stress455-vanilla](logs/stress455-vanilla.log) | vanilla | 4–5 Dec | generic/455 ×120 | 120 | 120 | 0 | |
| [stress455-patched](logs/stress455-patched.log) | patched | 4–5 Dec | generic/455 ×120 | 120 | 120 | 0 | |

The two full runs differ by one change of environment: `keyutils` was installed between them. Six tests
that were "not run" (no `keyctl`) on 17 Nov run on 4 Dec and fail on vanilla with
`add_key: Required key not available` (ext4/024, generic/397, 419, 421, 440, 593); generic/595 runs and passes.

To compare both kernels in the same environment, the 15 tests whose status differs, plus every failure,
were rerun 3 times on each kernel on 4 Dec (`*-diff3`). The same 10 tests fail on both kernels in 3 out of 3 runs:

| Test | Cause (same on both kernels) |
|---|---|
| ext4/024, generic/397, 398, 419, 421, 440, 593 | fscrypt: `add_key: Required key not available` in the guest |
| generic/563 | cgroup I/O accounting: `write has value of 0` (not in range) in the guest |
| generic/794 | ext4 append + shutdown: size rolled back (7.1 behaviour) |
| generic/805 | nested freeze / dm thaw (7.1 behaviour) |

The only difference: **generic/455 failed once on patched** (`testfile0.mark7 md5sum mismatched`, run 1 of 3).
It was then run 120 more times on each kernel, alternating the kernels with a fresh boot per round of 15
(8 rounds): 120/120 pass on both. Over all runs, generic/455 failed 1 time in 126 on patched and
0 times in 128 on vanilla. This is not distinguishable from noise at this sample size, but it is not
proven absent either. generic/482 (the other log-writes replay test) passed every time on both kernels.

**Conclusion.** Same failures on both kernels, for every test. The one exception is a single generic/455
failure in 126 runs on the patched kernel, which did not reproduce in 120 later runs.

Not-run reasons (vanilla-full): [vanilla-full.notrun.txt](vanilla-full.notrun.txt). Most are features
that ext4 does not have (reflink, dedupe, exchangerange: 179 tests), plus missing `fsgqa` users, DAX,
`scsi_debug` and fsverity tools.
