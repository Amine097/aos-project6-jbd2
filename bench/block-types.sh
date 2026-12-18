#!/bin/bash
# Per-structure breakdown of the logged metadata blocks (report Table "block types").
# Run as root in the patched kernel: bench/block-types.sh -d <dev> [-t <linux-5.15.144.tar.xz>] <outdir>
# Formats <dev> for each workload, records jbd2_delta_block events, then classifies the blocks with
# scripts/block-types.py. Workloads: fsync_bm f=1 and f=100 (4000 fsyncs), and the kernel build if -t.
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
DEV=''; TAR=''
while getopts d:t: o; do case $o in d) DEV=$OPTARG ;; t) TAR=$OPTARG ;; *) exit 2 ;; esac; done
shift $((OPTIND - 1)); OUT=${1:?outdir}; mkdir -p "$OUT"
T=/sys/kernel/tracing; mountpoint -q $T || mount -t tracefs nodev $T; echo 65536 > $T/buffer_size_kb
M=/tmp/aos-bt; mkdir -p $M
fresh() { mkfs.ext4 -F -q -O ^fast_commit -E lazy_itable_init=0,lazy_journal_init=0 "$DEV"; }
trace_on() { echo > $T/trace; echo 1 > $T/events/jbd2/jbd2_delta_block/enable; cat $T/trace_pipe > "$1" & TP=$!; }
trace_off() { sleep 1; echo 0 > $T/events/jbd2/jbd2_delta_block/enable; sleep 1; kill $TP; wait $TP 2>/dev/null || true; }
echo 1 > /sys/module/jbd2/parameters/delta_stats
for f in ${FREQS:-1 100}; do
    fresh; mount -t ext4 -o data=ordered "$DEV" $M; mkdir $M/bm
    trace_on /tmp/f$f.trace
    "$ROOT/bench/bin/fsync_bm" $M/bm $((2000 * f)) 4096 $f
    umount $M; trace_off
    python3 "$ROOT/scripts/block-types.py" "$DEV" /tmp/f$f.trace "$OUT/f$f.csv"
    gzip -c /tmp/f$f.trace > "$OUT/f$f.trace.gz"
done
if [[ -n $TAR ]]; then
    fresh; trace_on /tmp/kbuild.trace
    "$ROOT/bench/run_kcompile.sh" -d "$DEV" -t "$TAR" /tmp/kbuild
    trace_off; cp /tmp/kbuild.txt "$OUT/"
    python3 "$ROOT/scripts/block-types.py" "$DEV" /tmp/kbuild.trace "$OUT/kbuild.csv"
    gzip -c /tmp/kbuild.trace > "$OUT/kbuild.trace.gz"
fi
