#!/bin/bash
# Run fsync_bm once on a dedicated ext4 test device (data=ordered) and record the
# jbd2 statistics before and after. Run as root on the machine under test: inside
# the vng guest (scripts/vm.sh) or inside a normal VM.
#
# Usage: bench/run_fsync.sh -d <dev> [-m <mnt>] [-b <fsync_bm>] <num_files> <file_size> <fsync_freq> <outfile>
#   -d  block device of the test fs (vng: /dev/vda, VM: e.g. /dev/sdb). Never the root disk.
#   -m  mount point, must not be in use (default /tmp/aos-test)
#   -b  fsync_bm binary (default bench/bin/fsync_bm, built by scripts/setup-bench.sh)
# The test fs must be ext4 without fast_commit. Each run owns a temporary directory.
# Use the corrected fsync_bm (bench/fsync_bm.c): N files, 2*ceil(N/freq) fsyncs, wall-clock time.
#
# Example (vng):  scripts/vm.sh 'bench/run_fsync.sh -d /dev/vda 2000 4096 1 results/fsync_vanilla_n2000_f1.txt'
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=scripts/part2-device-safe.sh
source "$HERE/../scripts/part2-device-safe.sh"
die() { echo "error: $*" >&2; exit 1; }
usage() { sed -n '6,10p' "$0" >&2; exit 2; }

DEV='' MNT=/tmp/aos-test BM=$HERE/bin/fsync_bm
while getopts "d:m:b:h" o; do
    case $o in d) DEV=$OPTARG ;; m) MNT=$OPTARG ;; b) BM=$OPTARG ;; *) usage ;; esac
done
shift $((OPTIND - 1))
[ $# -eq 4 ] && [ -n "$DEV" ] || usage
N=$1 SZ=$2 FREQ=$3 OUT=$4

[ "$(id -u)" = 0 ] || die "must run as root"
[ -x "$BM" ] || die "$BM not found (run scripts/setup-bench.sh on the host)"
RDEV=$(readlink -e -- "$DEV")
part2_check_device "$RDEV"
FEATURES=$(part2_check_ext4 "$RDEV")
mountpoint -q "$MNT" 2>/dev/null && die "$MNT is already a mount point"
mkdir -p "$MNT" "$(dirname "$OUT")"
[[ ! -L $MNT && -z $(find "$MNT" -mindepth 1 -maxdepth 1 -print -quit) ]] ||
    die "mount point must be an empty directory: $MNT"
mount -t ext4 -o data=ordered "$RDEV" "$MNT"
workdir=
cleanup() {
    local status=$?
    [[ -z $workdir ]] || rm -rf -- "$workdir" || status=1
    umount "$MNT" || status=1
    exit "$status"
}
trap cleanup EXIT
workdir=$(mktemp -d "$MNT/aos-fsync.XXXXXXXX")
sync -f "$MNT"

J=$(ls -d /proc/fs/jbd2/"$(basename "$RDEV")"-* 2>/dev/null | head -1)
[ -n "$J" ] || die "no jbd2 stats for $DEV under /proc/fs/jbd2"
# Patched kernels (CONFIG_JBD2_DELTA_STATS) also expose byte-delta totals: reset them.
DELTA=
if [ -f "$J/delta" ]; then DELTA=$J/delta; echo reset > "$DELTA"; fi

{
    echo "== fsync_bm N=$N size=$SZ freq=$FREQ  dev=$DEV  $(date -Is)"
    echo "kernel: $(cat /proc/version)"
    echo "cpu: $(grep -m1 'model name' /proc/cpuinfo | cut -d: -f2-) x$(nproc), $(grep MemTotal /proc/meminfo | tr -s ' ')"
    echo "mount: $(grep " $MNT " /proc/mounts)"
    echo "$FEATURES"
    echo "-- jbd2 before"; cat "$J/info"
    # bench/measure-overhead.sh: trace only while fsync_bm runs, and time it alone.
    [[ -z ${AOS_TRACE_INSTANCE:-} ]] || echo 1 > "$AOS_TRACE_INSTANCE/tracing_on"
    if [[ -n ${AOS_TIME_LOG:-} ]]; then
        LC_ALL=C /usr/bin/time -f '%e,%U,%S,%M' -o "$AOS_TIME_LOG" \
            "$BM" "$workdir" "$N" "$SZ" "$FREQ"
    else
        "$BM" "$workdir" "$N" "$SZ" "$FREQ"
    fi
    [[ -z ${AOS_TRACE_INSTANCE:-} ]] || echo 0 > "$AOS_TRACE_INSTANCE/tracing_on"
    sync -f "$MNT"
    echo "-- jbd2 after"; cat "$J/info"
    if [ -n "$DELTA" ]; then echo "-- jbd2 delta (since start of run)"; cat "$DELTA"; fi
} 2>&1 | tee "$OUT"
