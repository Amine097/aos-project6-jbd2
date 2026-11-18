# Part 2 execution log — 18 November 2026

## Starting state and actions

- Confirmed branch `haythem/correctness` at `8a5139779c044a87f3352b832a4d0a1339e6e232`. The worktree already had changes to the benchmark, cross-check and both correctness runners, plus untracked configuration, scripts, results and report. The prior results were retained. Recorded starting index SHA-256 `8929cc997ba53a206946c1ce7135576046c2c3c1a21130609d424a991c029987`.
- Matched the running GNU build ID to the final patch tree and compared the installed boot artifacts. Matched patch IDs for all three supplied patches. The other installed `7.1.0-lab1-02+` has a course syscall modification in its local source tree. The old `7.1.0-aos+` backup has build #2 and separate build ID, with source attribution still pending. [Identity and disk survey](../results/part2-validation-20261118/environment/identity.txt)
- The VMware topology check refused `/dev/sda`, `/dev/sda1` and `/dev/sda2`, and accepted the three test partitions. Exercised the virtiofs major:minor branch with a substituted root-mount response and the real test device topology. A live vng guest was unavailable because `/dev/kvm` is absent and this workspace has no dedicated vng disk image. Direct superblock reads and tracefs attach remain privileged. [Safety and trace diagnostics](../results/part2-validation-20261118/environment/privileged-preflight.txt)
- The account inside the session has UID 1000. `sudo -n` reported that interactive authentication is required, and unprivileged `blkid`, bpftrace and dmesg returned permission errors. The previous `results/correctness/` and `results/perturbation/` directories were unwritable from the session, so new build and preflight evidence lives in [results/part2-validation-20261118](../results/part2-validation-20261118/). Runtime runners still write to their configured directories.
- Built xfstests from an archive of the existing checkout at `d07dca72d2455f4ba8c660ad4c008541ccccb707` in `/tmp/aos-part2-xfs.EKtjkRcN`. Used a local Ubuntu 26.04 package extraction to resolve the missing Autoconf macro, XFS handle headers and linker symlink. `make -j2` finished successfully on attempt 5. Copied the verified config to both the built tree and the existing checkout's previously absent `local.config`. Suite programs `fio`, `dbench`, `dump` and `lvm` were absent during the survey and may produce additional native skips. [Build and dependencies](../results/part2-validation-20261118/xfstests/build-state.txt)
- Downloaded a pinned CrashMonkey source archive to `/tmp/aos-part2-cm.W2oARz5v`. The first userspace build failed on missing fixed-width integer declarations, and the workload build subsequently failed on an obsolete xattr include. Built the harness and three workloads with `GPP='g++ -include cstdint'` and the recorded xattr compatibility change. Reproduced the module failure after correcting Kbuild source placement and the `access_ok` signature. [Build state](../results/part2-validation-20261118/crashmonkey/build-state.txt)
- Used an isolated source archive and `-j2` targeted builds under `ci-linux/`. Built the final tree with `CONFIG_JBD2_DELTA_STATS=y` and `n` using `CONFIG_WERROR=y` and checked the archive symbols. Reversed one patch at a time in the temporary archive, byte-checked the affected source files against each intended commit, and built the same kernel directories for patch 2, patch 1 and vanilla. The running kernel and its source checkout were used for read-only provenance and the external module build. [Build logs and symbols](../results/part2-validation-20261118/kernel/)
- Kernel checkpatch passed on all three patch streams. Passing the tracked filenames directly could cause this version of checkpatch to lint the patch text as C/source input. The CI call now passes each patch via stdin. [checkpatch output](../results/part2-validation-20261118/kernel/checkpatch.txt)

## Minimal restart on this VMware guest

The privileged attempt stops at `sudo -n blkid -p /dev/sdb1` when credentials are unavailable. Authenticate with `sudo -v` in the VMware terminal running the remainder of this sequence. Verify the running build and the three disposable partitions before continuing. Use a new output prefix for each run.

```sh
cd ~/aos-project
sudo -v
uname -a
findmnt -n -o SOURCE,MAJ:MIN,FSTYPE /
lsblk -o PATH,MAJ:MIN,SIZE,FSTYPE,MOUNTPOINTS,PARTLABEL /dev/sda /dev/sdb
sudo blkid -p /dev/sdb1
sudo dumpe2fs -h /dev/sdb1 | grep '^Filesystem features:'
```

Continue only with the verified TEST/SCRATCH/LOGWRITES layout and an ext4 TEST superblock without `fast_commit`. Use the same machine and mount settings for each kernel. The mixed test requires both custom tracepoints used by the runner, so run it on the final patch build. Stats and latency traces also apply to vanilla. On this layout, the trace device ID is `8388625`.

```sh
build=patch3
stamp=$(date -u +%Y%m%dT%H%M%SZ)
for trace in scripts/jbd2-{stats,latency,delta}.bt; do
    sudo bpftrace --dry-run "$trace" 8388625
done
sudo scripts/jbd2-crosscheck.sh -d /dev/sdb1 -n 200 \
    -o "results/correctness/$stamp-$build-crosscheck"
sudo scripts/test-delta.sh -d /dev/sdb1 "results/correctness/$stamp-$build-test-delta.txt"
for freq in 1 3 5; do
    sudo bench/measure-overhead.sh -d /dev/sdb1 -k "$build" -r 5 -n 2000 -s 4096 -f "$freq"
done
xf=/tmp/aos-part2-xfs.EKtjkRcN
sudo scripts/run-xfstests.sh -x "$xf" -k "$build" -n
sudo scripts/run-xfstests.sh -x "$xf" -k "$build" -g quick -y
sudo scripts/run-xfstests.sh -x "$xf" -k "$build" -t 'generic/455 generic/482' -y
```

Inspect the dry-run, each cross-check summary and the mixed-test log before proceeding to conclusions. If quick cannot finish, run `-t 'generic/001 generic/002 generic/013'` with the same runner as a smoke subset. Preserve `.check.log`, `.status.txt`, `.details/`, and the native `.notrun` reasons. For missing device-mapper targets verify `sudo modprobe dm-log-writes`, `sudo modprobe dm-thin-pool` and `sudo dmsetup targets`, then repeat the two explicit replay tests. The current prerequisites and source-derived capacity limits are in [capacity.reasons](../results/part2-validation-20261118/xfstests/capacity.reasons).

The temporary xfstests build is retained for this VM session. If `/tmp` has been cleared, rebuild the existing checkout at the recorded commit. The successful local method used `apt-get download xfslibs-dev pkgconf pkgconf-bin libpkgconf7 libtool-bin`, extracted each package with `dpkg-deb -x`, and used the extraction's `usr/bin`, `usr/share/aclocal`, headers and libraries via `PATH`, `ACLOCAL_PATH`, `CPPFLAGS`, `LDFLAGS` and `LD_LIBRARY_PATH`. The development linker symlink `libhandle.so` needed a local `libhandle.so.1` symlink to the installed matching runtime. Ran `aclocal -I m4`, `autoheader`, `autoconf`, then `make -j2`. Use the repository's verified config for the built tree.

## Other kernel boots and CrashMonkey

For vanilla, recover a build record tying build #2 to the exact base commit, or produce an independently verified image from the base. Boot only after the operator has approved and identified the exact image and matching modules. A `.old` image can share the same release string and therefore the same module directory name as #3, so pairing the image with the correct modules and initrd is essential. Use one build at a time on a host with a separate suitable build volume or adequate headroom, archive each config plus image hash, and assign distinct release suffixes to intermediate images. Retake all timing batches with the same runner and source-built benchmark. Compare paired CSVs using `python3 scripts/part2-audit.py --vanilla-csv PATH --patched-csv PATH`. Verify running build IDs, source commits and configs before interpreting the comparison.

To reproduce the CrashMonkey userspace build, extract the archive at the recorded upstream commit, apply [the three xattr include changes](../scripts/compat/crashmonkey-seq1-xattr.patch) using `patch -p1`, then run this from its source root.

```sh
cm=$PWD
make -C code -j2 'GPP=g++ -include cstdint' c_harness user_tools permuters \
    "$cm/code/../build/tests/seq1/j-lang1.so" \
    "$cm/code/../build/tests/seq1/j-lang2.so" \
    "$cm/code/../build/tests/seq1/j-lang3.so"
```

For the module attempt, copying the module C sources and local headers into `build/`, writing `obj-m := cow_brd.o disk_wrapper.o` to `build/Kbuild`, and running `make -C /lib/modules/$(uname -r)/build M="$cm/build" -j2 modules` reaches the Linux 7.1 API errors. Updating the validation call to the modern two-argument `access_ok` removes that specific error. A full, validated modern block-driver port is required before loading a module or interpreting crash-point checker results. [Original Kbuild invocation](../results/part2-validation-20261118/crashmonkey/module-original.log) · [Current Kbuild diagnostics](../results/part2-validation-20261118/crashmonkey/module-kbuild.log) · [Targeted API attempt](../results/part2-validation-20261118/crashmonkey/module-access-ok.log)
