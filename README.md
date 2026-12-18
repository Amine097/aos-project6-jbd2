# CS-477 Project 6 — ext4 journal write overhead instrumentation

EPFL CS-477 Advanced Operating Systems, autumn 2026. Team "Triple Fault": Mohamed Amine Nouira, Haythem Malek, Nils Caspar.

**Final report:** [`report/final/report.pdf`](report/final/report.pdf) (source `report.tex`).
**Slides:** [`report/presentation/slides.pdf`](report/presentation/slides.pdf).
**Patch:** [`patches/`](patches/), three commits on Linux v7.1 (`8cd9520d`); apply with
`scripts/get-linux.sh` (or `git am patches/*.patch` in a v7.1 tree) and enable `CONFIG_JBD2_DELTA_STATS`.

## Goal

With ext4 in `data=ordered` mode, jbd2 writes a full 4 KiB image of every modified
metadata block into the journal, even when an operation changed only a few bytes.
We write a **standalone instrumentation patch** on top of Linux v7.1.0
(`8cd9520d35a6c38db6567e97dd93b1f11f185dc6`) that:

- captures a **pre-image** of each journaled metadata buffer before it is modified;
- captures a consistent, **transaction-scoped post-image** at commit time;
- reports the exact byte difference, which gives a lower bound on the bytes the
  journal actually needs, while leaving jbd2 semantics (ordering, recovery) unchanged.

Scope: ext4 **without fast_commit**. Comparing against ext4 with fast_commit is optional.
Perturbing performance is allowed.

Edge cases required by the project sheet:
- **Unknown pre-image** (for example a new directory block where `.`/`..` are written
  blindly): count the full 4 KiB, or diff against a zeroed buffer.
- **Unknown post-image** (for example freed extent blocks, which are not journaled):
  no after-image payload, but **count the revoke-record bytes**.

Evaluation: workloads from the
[ATC'24 Fast Commit artifact](https://github.com/harshadjs/fast-commit-atc-2024/tree/main/benchmarks):
fsync_bm (1 thread, 3 fsync frequencies), Filebench varmail (`varmail_1.f`, `varmail_10.f`),
and kernel compilation. Correctness is checked with xfstests (TA answer, 18 Nov).

## Using the patch

With the patched kernel and `CONFIG_JBD2_DELTA_STATS=y`:

- `cat /proc/fs/jbd2/<dev>/delta` (`<dev>` as in `/proc/fs/jbd2/`, e.g. `vda-8`): totals since mount (`logged_bytes`, `needed_bytes`, changed
  bytes and runs, new blocks, blocks without pre-image, frozen blocks, revoke records...). Writing to
  the file resets them.
- `echo 0|1 > /sys/module/jbd2/parameters/delta_stats`: turn capture off/on (all journals).
- Tracepoints `jbd2:jbd2_delta_commit` (one event per transaction) and `jbd2:jbd2_delta_block`
  (one per logged block); see `scripts/jbd2-delta.bt` and `bench/trace-commits.sh`.

## Reproducing the report

Every number in the report comes from a file under `results/`; the LaTeX source has comments
naming the file behind most numbers.

| Report | Data | Produced by |
|---|---|---|
| §3 Motivation, Figure 1 and Table 1 (unmodified 7.1, with/without fast commit) | `results/motivation/` (`summary.md`, raw `*.trace`/`*.txt`; `incomplete/` = stalled runs set aside, `untraced/` = f=100 fast-commit runs without bpftrace) | `bench/motivation.sh` + `scripts/jbd2-motivation.bt`, summary `scripts/motivation-summary.py`, figure `report/final/fig/make_motivation.py` |
| §4.4 checksum weight | `results/fsync_patched-series_n2000_f1_csum-{on,off}_r*.txt` | `bench/run_fsync.sh` |
| §6 Table 4 (accounting test) | `results/test-delta_patched-series{,-debug}.txt` | `scripts/test-delta.sh` |
| §6 xfstests, generic/455 | `results/correctness/xfstests/` (README + logs) | `scripts/run-xfstests.sh`, `scripts/compare-xfstests.py` |
| §6 failed allocations, journal aborts, lost fsyncs | `results/correctness/faults/` (`lostack*.txt` and `lostack-vanilla-debug/` for the lost-fsync test; the latter on the unmodified kernel with the debug config, one VM per round) | `bench/faults/` (guest scripts, fault-injection kernel config `faults.config`) |
| §7 Table 5, Figure 3 | `results/fsync/` (5 runs per f), `results/varmail{1,10}_patched_2cpu_rep*`, `results/kcompile_patched_8cpu_rep*`, per-commit logs in `results/commits/` | `bench/run_fsync.sh`, `bench/run_varmail.sh`, `bench/run_kcompile.sh`, `bench/trace-commits.sh`; figure and table `report/final/fig/make_eval.py` |
| §7 Table 6 (logged blocks by ext4 structure, f=1) | `results/blocktypes/f1.csv` | `bench/block-types.sh`, `scripts/block-types.py` |
| §7 kernel build issues no fsync | `results/kcompile_fsynccount.summary.txt` | `bench/count-sync-kcompile-guest.sh` |
| §8 Perturbation, Table 7 top (capture off vs on) | `results/perturbation/fsync_patched_vng20cpu_r15_20261213/` (`runs.csv`, `metadata.txt`) | `bench/measure-overhead.sh`, `report/final/fig/make_perturbation.py` |
| §8 unmodified vs patched, Table 7 bottom, Figure 4 | `results/perturbation/*_20261218/`, summary `results/perturbation/vanilla-comparison-20261218.md` | unmodified kernel: `AOS_VANILLA=1 bench/measure-overhead.sh` on v7.1 built from the same config; `scripts/perturbation-vanilla.py`, `report/final/fig/make_perturbation_vanilla.py` |

fsync_bm is run with `N = 2000 * f` files, so every frequency issues 4000 fsyncs; varmail uses the
artifact's `varmail_1.f` and `varmail_10.f`; the kernel build is Linux 5.15.144 `defconfig`, `make -j8`.

## Repository layout

```
patches/    our kernel patch series (git format-patch against 8cd9520d), the main deliverable
scripts/    setup, build, VM, and patch round-trip scripts (see below)
bench/      benchmark runners that execute on the machine under test (guest or VM)
results/    raw benchmark output, committed
report/     report and slides sources
docs/       official project sheet and grading (PDFs + transcription in docs/project6.md)
```

These are **not** in the repo (see `.gitignore`); each member recreates them locally:
`linux/` (kernel tree), `fast-commit-atc-2024/` (artifact checkout), `disks/` (test images),
`bench/bin/` (built benchmarks), `build.log`.

| Script | What it does |
|---|---|
| `scripts/get-linux.sh [-f] [dir]` | Fetches Linux at 8cd9520d (shallow) into `linux/` and applies `patches/*.patch` with `git am` on branch `aos`. `-f` recreates an existing `aos` branch. |
| `scripts/export-patches.sh [dir]` | Regenerates `patches/` from the commits `8cd9520d..HEAD` in `linux/`. |
| `scripts/build-kernel.sh [dir]` | Creates a `.config` if there is none (`vng --kconfig`, or `defconfig`), merges `scripts/aos.config`, builds. |
| `scripts/setup-bench.sh` | Clones the ATC'24 artifact at a pinned commit and builds `bench/bin/fsync_bm`. |
| `scripts/mkdisk.sh <img\|dev> [size]` | Creates the test filesystem: ext4, no fast_commit, no lazy init. **Erases the target.** |
| `scripts/vm.sh ['cmd']` | Option A only: boots `linux/` in a throwaway virtme-ng guest. |
| `bench/run_fsync.sh -d <dev> N SIZE FREQ OUT` | Mounts the test device with `data=ordered`, runs fsync_bm, and records machine info and `/proc/fs/jbd2/<dev>-*/info` before and after (plus `/proc/fs/jbd2/<dev>-*/delta` on a patched kernel). |
| `scripts/test-delta.sh -d <dev> [OUT]` | Sanity test of the patch, run as root in the patched kernel: a mixed metadata workload (including frozen buffers and revokes), then accounting invariants, a per-transaction comparison with `jbd2_run_stats`, and a dmesg/kmemleak check. |
| `scripts/jbd2-{stats,latency,delta}.bt <encoded-dev>` | bpftrace on the jbd2 tracepoints: transactions and blocks, commit latency, per-commit byte deltas (patched). `encoded-dev = (major << 20) \| minor`. |
| `scripts/jbd2-crosscheck.sh -d <dev>` | Runs fsync_bm under `jbd2-stats.bt` and compares with `/proc/fs/jbd2/<dev>/info`. |
| `scripts/part2-prepare-disk.sh --erase-test-disk <disk>` | Splits a disposable disk into xfstests TEST / SCRATCH / LOGWRITES partitions. **Erases the disk.** |
| `scripts/run-xfstests.sh -x <xfstests-dev> -k <label> [-g quick \| -t 'ids'] -y` | Runs xfstests on those devices, results in `results/correctness/xfstests/<label>/`. |
| `bench/measure-overhead.sh -d <dev> [-r 5] [-f "1 10 100"]` | Perturbation: patched kernel, `delta_stats` on vs off, fresh mkfs before each run; summary with `scripts/perturbation-summary.py`. **Reformats `<dev>`.** |

All scripts locate the repo from their own path, so the clone can live anywhere.

**Debug kernel.** To catch locking and memory bugs in the patch, build a second tree with
`scripts/debug.config` (lockdep, KASAN, kmemleak) and run `scripts/test-delta.sh` in it. Keep it
separate from the measurement tree, for example as a git worktree:

```sh
git -C linux worktree add -b aos-debug ../linux-debug aos
cp linux/.config linux-debug/ && cat scripts/debug.config >> linux-debug/.config
make -C linux-debug olddefconfig && make -C linux-debug -j$(nproc)
LINUX_DIR=$PWD/linux-debug VM_MEM=4G scripts/vm.sh 'scripts/test-delta.sh -d /dev/vda'
```

## Setup

Common first steps (on the build machine):

```sh
git clone <team-repo-url> aos-project && cd aos-project
scripts/get-linux.sh        # ~250 MB shallow fetch, then applies patches/
scripts/setup-bench.sh      # needs gcc; static libc (libc6-dev) preferred
```

Do not put the kernel tree on a slow or synced filesystem (OneDrive, `/mnt/c` in WSL,
VirtualBox shared folders). A full build needs about 15 GB of free disk.

### Option A — virtme-ng (WSL2 or native Linux with KVM). Recommended.

The kernel boots in a QEMU/KVM guest in about 8 s and sees the host filesystem, so there
is no install step and a kernel panic only kills the guest.

```sh
sudo apt install build-essential flex bison bc libelf-dev libssl-dev dwarves \
                 qemu-system-x86 virtme-ng busybox-static e2fsprogs
sudo usermod -aG kvm $USER       # then log in again (WSL: wsl --shutdown)

scripts/build-kernel.sh 2>&1 | tee build.log     # first build is a few minutes with -j20
scripts/mkdisk.sh disks/test.img 4G              # becomes /dev/vda in the guest
scripts/vm.sh                                    # root shell in the new kernel; exit to leave
scripts/vm.sh 'bench/run_fsync.sh -d /dev/vda 2000 4096 1 results/fsync_vanilla_n2000_f1.txt'
```

Inside the guest the host filesystem is read-only, except `results/`. Commands start in
the current host directory, so repo-relative paths work. Environment overrides:
`LINUX_DIR`, `DISK`, `VM_MEM` (default 2G), `VM_CPUS`.

### Option B — a normal VM (the Lab 1 workflow: VMware, VirtualBox, UTM/QEMU)

Use this if you cannot run KVM (macOS, Windows without WSL2). On Apple Silicon this is an
**arm64** VM. That is fine for byte counts, but timing numbers must come from the
measurement machine (see Conventions). Everything below happens **inside the VM**.

1. Set up the Ubuntu 26.04 VM and install the packages as in Lab 1.
2. Add a **second virtual disk** (4 GiB or more) to the VM for the benchmarks. Find its
   name with `lsblk` (typically `/dev/sdb` or `/dev/vdb`). Never use the root disk.
3. Clone this repo, then run `scripts/get-linux.sh` and `scripts/setup-bench.sh`.
4. Configure the kernel as in Lab 1 (`make x86_64_defconfig` or `make defconfig` on arm64,
   then merge the course `ci/kernel.config`). Optionally set a `LOCALVERSION` such as
   `-aos`. Then run `scripts/build-kernel.sh`, which keeps your `.config` and adds
   `scripts/aos.config`.
5. Install and boot it: `cd linux && sudo make modules_install install && sudo update-grub && sudo reboot`.
   Take a VM snapshot first.
6. Create the test filesystem and run:
   ```sh
   sudo scripts/mkdisk.sh /dev/sdb       # asks for confirmation
   sudo bench/run_fsync.sh -d /dev/sdb 2000 4096 1 results/fsync_vanilla_n2000_f1.txt
   ```

## Kernel development workflow

The kernel tree and the team repo are two separate git repositories.

1. Work in `linux/` on top of branch `aos` (or on your own branch based on it), in small
   commits with kernel-style messages (`jbd2: ...`, `ext4: ...`).
2. Rebuild with `scripts/build-kernel.sh` (or `make -j$(nproc)` in `linux/`), then boot and measure.
3. When a change is ready, run `scripts/export-patches.sh`. It rewrites `patches/` from
   your commits. Commit `patches/` in the team repo on the branch of the corresponding issue.
4. After pulling patch changes from others: `scripts/get-linux.sh -f` resets branch `aos`
   to the base plus the new `patches/`. Rebase your own kernel branch onto it
   (`git -C linux rebase aos <your-branch>`) before exporting again. Otherwise your export
   would drop their commits.

`patches/` is generated: never edit `.patch` files by hand. If two people change the
kernel at the same time, the second one to merge rebases their kernel branch and re-exports.

## fsync_bm pitfalls

The artifact's `fsync_bm.c` has two quirks. `bench/fsync_bm.c` fixes both, and
`scripts/setup-bench.sh` builds `bench/bin/fsync_bm` from it; all results in the report use the
fixed binary, except the checksum experiment (report §4.4), which used the original one:

1. **The loop counter is incremented twice per iteration** (`i++` in the body and in the
   `for`), so `i` takes the values 0, 2, 4, … `num_files=N` creates **N/2 files**. Each
   fsync'ed file gets 2 fsyncs (after `open` and after `write`), and a file is fsync'ed
   when `i % freq == 0`. So **freq 1 and freq 2 behave the same** (every file). In general
   one file in `freq / gcd(freq, 2)` is fsync'ed. Example: N=2000, freq=1 gives 1000 files
   and "2000 fsyncs issued".
2. **"total time" comes from `clock()`**: it is the process CPU time, not wall-clock
   time, and it excludes the time spent blocked in fsync. For latency or throughput, use
   wall-clock time or the jbd2 commit statistics instead.

When choosing the 3 fsync frequencies, use odd values or account for the halving.

## Conventions

- **Branches:** `main` must always build and run. Work happens on topic branches linked to the
  issues (#1 patch, #2 correctness and perturbation, #3 workloads); `main` holds the final state.
  Never force-push `main`.
- **CI** (GitHub Actions, `.github/workflows/ci.yml`) runs on every push and every PR: `git am` of `patches/` on
  8cd9520d plus checkpatch, a `-Werror` build of `fs/jbd2/` and `fs/ext4/` with
  `CONFIG_JBD2_DELTA_STATS` on and off, and shellcheck on the scripts. Keep it green. Reproduce
  it locally with `scripts/ci.sh scripts` and `scripts/ci.sh kernel on|off`, which use their own
  `ci-linux/` tree.
- **Never commit** the kernel tree, disk images, or binaries. The repo holds patches,
  scripts, results, and the report.
- **Timing and perturbation numbers come from one machine only.** The perturbation runs all
  come from one laptop (i7-13650HX, KVM guest with 20 vCPUs) and every timing number in the report is measured there, on the same
  kernel config and VM sizing. Byte counts barely depend on the machine, so anyone can
  produce them. Results record the kernel version and CPU in their header. Repeat timing
  runs (≥ 5) and report the spread.
- **Results naming:** `results/<workload>_<kernel>_<params>.txt`, for example
  `fsync_vanilla_n2000_f1.txt` or `varmail1_patched_v2.txt`. `<kernel>` is `vanilla` or
  `patched` plus a short tag; record the patch commit in the run header.
- **Correctness:** run xfstests `quick` and `generic/455 generic/482` (separate test and
  scratch devices, never the root fs) on vanilla and patched: same failures = no regression.
- The artifact's prebuilt `bin/` and `kernel-images/` are untrusted. Build from source only.

## Status

Done: patch (3 commits, CI green with the option on and off), motivation on unmodified 7.1,
evaluation on the three workloads, xfstests and fault injection, perturbation, slides (16 Dec) and
final report (18 Dec).
