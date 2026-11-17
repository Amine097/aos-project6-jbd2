#!/bin/bash
# Guest-side sanity test of the delta instrumentation (run as root in the patched kernel).
# Runs a mixed metadata workload (creates, deletes with revokes, renames, truncates, and
# concurrent fsyncs to provoke frozen buffers), then checks invariants:
#   - meta_blocks == known + new + nopre, and pre_nomem == 0
#   - per transaction: meta + desc + revoke + commit == blocks_logged of jbd2_run_stats
#   - no WARN/BUG/KASAN/lockdep report in dmesg, no kmemleak leak (debug kernel,
#     scripts/debug.config: a kmemleak scan is triggered at the end)
# Usage: scripts/test-delta.sh -d <dev> [-m <mnt>] [outfile]   (the fs on <dev> is reused, d/ wiped)
set -euo pipefail
HERE=$(cd "$(dirname "$0")/.." && pwd)
DEV='' MNT=/tmp/aos-test
while getopts "d:m:" o; do case $o in d) DEV=$OPTARG ;; m) MNT=$OPTARG ;; *) exit 2 ;; esac; done
shift $((OPTIND - 1)); OUT=${1:-/dev/stdout}
[ -b "$DEV" ] || { echo "usage: $0 -d <dev> [-m mnt] [out]" >&2; exit 2; }
T=/sys/kernel/tracing
mountpoint -q $T || mount -t tracefs nodev $T
TMP=$(mktemp -d)
mkdir -p "$MNT"; mount -t ext4 -o data=ordered "$DEV" "$MNT"; trap 'umount "$MNT" 2>/dev/null || true; rm -rf "$TMP"' EXIT
KMEMLEAK=/sys/kernel/debug/kmemleak
mountpoint -q /sys/kernel/debug || mount -t debugfs nodev /sys/kernel/debug 2>/dev/null || true
[ -w $KMEMLEAK ] && echo clear > $KMEMLEAK
J=$(ls -d /proc/fs/jbd2/"$(basename "$(readlink -f "$DEV")")"-* | head -1)
[ -f "$J/delta" ] || { echo "no $J/delta: kernel without CONFIG_JBD2_DELTA_STATS" >&2; exit 1; }
rm -rf "$MNT/d"; mkdir "$MNT/d"; sync
dmesg -C
echo 0 > $T/tracing_on; echo > $T/trace; echo 16384 > $T/buffer_size_kb
echo 1 > $T/events/jbd2/jbd2_run_stats/enable
echo 1 > $T/events/jbd2/jbd2_delta_commit/enable
echo reset > "$J/delta"; echo 1 > $T/tracing_on

D=$MNT/d
# 1. small files + fsync (fsync_bm style)
"$HERE/bench/bin/fsync_bm" "$D" 400 4096 1 >/dev/null
# 2. directories, renames, deletes (dir blocks: new pre-image; revokes)
for i in $(seq 1 200); do mkdir -p "$D/x$i/y"; echo $i > "$D/x$i/y/f"; done
for i in $(seq 1 200); do mv "$D/x$i" "$D/z$i"; done
rm -rf "$D"/z*
# 3. big fragmented files -> extent tree blocks, then delete -> revokes
for i in 1 2 3; do
  for k in $(seq 0 2 400); do dd if=/dev/zero of="$D/big$i" bs=4k count=1 seek=$k conv=notrunc status=none; done
done
sync; truncate -s 100k "$D/big1"; rm -f "$D/big2" "$D/big3"
# 4. concurrent writers + fsync loop: running transaction modifies buffers being committed
( for k in $(seq 1 300); do echo $k > "$D/c_a_$k"; done ) &
( for k in $(seq 1 300); do touch "$D/c_b_$k"; sync -f "$D" ; done ) &
( for k in $(seq 1 300); do echo $k >> "$D/log"; sync "$D/log"; done ) &
wait
rm -rf "$D"/c_*; sync
# 5. 8 writers in one directory while commits are forced: the running transaction gets write
#    access to buffers (inode table, bitmaps, directory) that the committing transaction has
#    not logged yet, which makes jbd2 freeze them (b_frozen_data path)
mkdir "$D/s"
for w in 1 2 3 4 5 6 7 8; do ( for k in $(seq 1 3000); do : > "$D/s/w${w}_$k"; done ) & done
( for k in $(seq 1 300); do sync -f "$D"; done ) &
wait
rm -rf "$D/s"; sync
echo 0 > $T/tracing_on

{
echo "== test-delta $(date -Is) kernel $(uname -r)"
cat "$J/delta"
echo "-- checks"
awk '/^meta_blocks/{m=$2} /^known_blocks/{k=$2} /^new_blocks/{n=$2} /^nopre_blocks/{p=$2} /^pre_nomem/{nm=$2}
     END{ok=(m==k+n+p); printf "meta == known+new+nopre: %s (%d vs %d)\n", ok?"OK":"FAIL", m, k+n+p;
         printf "pre_nomem == 0: %s\n", nm==0?"OK":"FAIL"}' "$J/delta"
awk '/^frozen_blocks/{f=$2} END{printf "frozen path exercised: %s (%d blocks)\n", (f > 0) ? "OK" : "NO (rerun with more CPUs)", f}' "$J/delta"
# per-transaction comparison with jbd2's own blocks_logged
grep -o 'jbd2_run_stats: .*' $T/trace | sed -E 's/.*tid ([0-9]+) .*blocks_logged ([0-9]+).*/\1 \2/' | sort > "$TMP/rs"
grep -o 'jbd2_delta_commit: .*' $T/trace | sed -E 's/.*tid ([0-9]+) .* meta ([0-9]+) .* desc ([0-9]+) revoke_blocks ([0-9]+) .* commit ([0-9]+) frozen.*/\1 \2 \3 \4 \5/' |
  awk '{print $1, $2+$3+$4+$5}' | sort > "$TMP/dc"
echo "transactions traced: run_stats $(wc -l < "$TMP/rs"), delta_commit $(wc -l < "$TMP/dc")"
if cmp -s "$TMP/rs" "$TMP/dc"; then echo "per-tx logged blocks match jbd2_run_stats: OK"
else echo "per-tx logged blocks match jbd2_run_stats: FAIL"; diff "$TMP/rs" "$TMP/dc" | head; fi
if grep -iE "WARNING|BUG:|KASAN|lockdep|possible .*deadlock|kmemleak|circular locking" <(dmesg) >/dev/null; then
  echo "dmesg: FAIL"; dmesg | grep -iE -A5 "WARNING|BUG:|KASAN|lockdep|deadlock|kmemleak" | head -60
else echo "dmesg clean: OK"; fi
if [ -r /proc/lockdep_stats ]; then
  # lockdep turns itself off after its first report: make sure it was still checking.
  if grep -qE "debug_locks: +1" /proc/lockdep_stats; then echo "lockdep active: OK"
  else echo "lockdep active: FAIL (turned off)"; fi
fi
if [ -w $KMEMLEAK ]; then
  # Unmount first: every pre-image must be freed by then, with the journal.
  umount "$MNT"
  echo scan > $KMEMLEAK; sleep 5; echo scan > $KMEMLEAK
  if [ -s $KMEMLEAK ]; then echo "kmemleak: FAIL"; head -40 $KMEMLEAK
  else echo "kmemleak clean: OK"; fi
else echo "kmemleak: not available (non-debug kernel)"; fi
} | tee "$OUT"
