#!/bin/bash
# Kernel compilation workload (artifact's workloads/kernel-compile: untar linux-5.15.144, defconfig, make -j)
# on a dedicated ext4 test device (data=ordered), with the jbd2 delta counters of the whole workload and
# one line per commit (bench/trace-commits.sh). Run as root on the patched kernel, in vng or in a VM.
#
# Usage: bench/run_kcompile.sh -d <dev> -t <linux-5.15.144.tar.xz> [-j jobs] <outprefix>
#   writes <outprefix>.txt (run log, /proc delta counters) and <outprefix>.commits.log
#
# Two build fixes for a recent host toolchain, which do not change what is written to the fs much:
#  - GCC >= 15 defaults to C23, which 5.15's realmode code does not build with: CC="gcc -std=gnu11"
#    (the main kernel objects still get -std=gnu89 from the kernel Makefile).
#  - OpenSSL 4 has no ENGINE API, which 5.15's scripts/extract-cert needs: the trusted-keyring and
#    signature options are turned off after defconfig (no certificate is embedded in defconfig anyway).
# Workload bytes = size of the tree after the build (du -sb): sources + objects.
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
die() { echo "error: $*" >&2; exit 1; }
DEV='' TAR='' JOBS=$(nproc)
while getopts 'd:t:j:h' o; do
    case $o in d) DEV=$OPTARG ;; t) TAR=$(readlink -e -- "$OPTARG") ;; j) JOBS=$OPTARG ;; *) sed -n '6,7p' "$0" >&2; exit 2 ;; esac
done
shift $((OPTIND - 1))
[[ -n $DEV && -n $TAR && $# == 1 ]] || { sed -n '6,7p' "$0" >&2; exit 2; }
OUT=$(readlink -m -- "$1")
[[ $(id -u) == 0 ]] || die "must run as root"
M=$(mktemp -d /tmp/aos-kcompile.XXXXXX)
mount -t ext4 -o data=ordered "$DEV" "$M"
trap 'umount "$M"; rmdir "$M"' EXIT
J=$(ls -d /proc/fs/jbd2/"$(basename "$(readlink -e "$DEV")")"-*)
[[ -f $J/delta ]] && echo reset > "$J/delta"

build() {
    set -e
    cd "$M"
    tar -xf "$TAR"
    cd linux-5.15.144
    make -s defconfig
    ./scripts/config --enable EXPERT --enable CFG80211_CERTIFICATION_ONUS \
        --disable CFG80211_REQUIRE_SIGNED_REGDB --disable CFG80211_USE_KERNEL_REGDB_KEYS \
        --disable SYSTEM_DATA_VERIFICATION --disable SYSTEM_TRUSTED_KEYRING \
        --disable SYSTEM_REVOCATION_LIST --disable SYSTEM_BLACKLIST_KEYRING \
        --disable MODULE_SIG --disable INTEGRITY_PLATFORM_KEYRING
    make -s olddefconfig
    make -s -j"$JOBS" CC="gcc -std=gnu11"
    ls -la vmlinux arch/x86/boot/bzImage
    sync -f "$M"
    echo "workload_bytes $(du -sb "$M/linux-5.15.144" | cut -f1)"
}
export -f build; export M TAR JOBS
{
    echo "== kernel compile linux-5.15.144 defconfig make -j$JOBS  dev=$DEV  $(date -Is)"
    echo "kernel: $(cat /proc/version)"
    echo "cpu: $(nproc) CPUs, $(grep MemTotal /proc/meminfo | tr -s ' ')"
    echo "mount: $(grep " $M " /proc/mounts)"
    s=$SECONDS
    "$HERE/trace-commits.sh" -d "$DEV" -o "$OUT.commits.log" -- bash -c build
    echo "wall_s $((SECONDS - s))"
    echo "-- jbd2 after"; cat "$J/info"
    if [[ -f $J/delta ]]; then echo "-- jbd2 delta (since mount)"; cat "$J/delta"; fi
} 2>&1 | tee "$OUT.txt"
