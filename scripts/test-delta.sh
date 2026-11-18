#!/bin/bash
# Guest-side sanity test of the delta instrumentation (run as root in the patched kernel).
# Runs a mixed metadata workload (creates, deletes with revokes, renames, truncates, and
# concurrent fsyncs to provoke frozen buffers), then checks invariants:
#   - meta_blocks == known + new + nopre, and pre_nomem == 0
#   - per transaction: meta + desc + revoke + commit == blocks_logged of jbd2_run_stats
#   - no WARN/BUG/KASAN/lockdep report in dmesg, no kmemleak leak (debug kernel,
#     scripts/debug.config: a kmemleak scan is triggered at the end)
# Usage: scripts/test-delta.sh -d <dev> [-m <mnt>] [outfile]   (uses a private workload directory)
set -euo pipefail
HERE=$(cd "$(dirname "$0")/.." && pwd)
DEV='' MNT=/tmp/aos-test
while getopts "d:m:" o; do case $o in d) DEV=$OPTARG ;; m) MNT=$OPTARG ;; *) exit 2 ;; esac; done
shift $((OPTIND - 1)); OUT=${1:-/dev/stdout}
(( EUID == 0 )) || { echo "Run with sudo" >&2; exit 1; }
# shellcheck source=scripts/part2-device-safe.sh
source "$HERE/scripts/part2-device-safe.sh"
DEV=$(readlink -e -- "$DEV")
part2_check_device "$DEV"
part2_check_ext4 "$DEV"
TRACEFS=/sys/kernel/tracing
mountpoint -q "$TRACEFS" || { echo "Mount tracefs at $TRACEFS first" >&2; exit 1; }
TMP=$(mktemp -d)
T="$TRACEFS/instances/aos-delta-${TMP##*.}"
mounted=0
D=
cleanup() {
    local status=$?
    if [[ -d $T ]]; then
        echo 0 > "$T/tracing_on" || status=1
        rmdir "$T" || status=1
    fi
    if (( mounted )); then
        [[ -z $D ]] || rm -rf -- "$D" || status=1
        umount "$MNT" || status=1
    fi
    rm -rf -- "$TMP" || status=1
    exit "$status"
}
trap cleanup EXIT
mkdir -p "$MNT"
if mountpoint -q "$MNT" || [[ -L $MNT || -n $(find "$MNT" -mindepth 1 -maxdepth 1 -print -quit) ]]; then
    echo "Mount point must be an empty directory: $MNT" >&2
    exit 1
fi
mount -t ext4 -o data=ordered "$DEV" "$MNT"
mounted=1
D=$(mktemp -d "$MNT/aos-delta.XXXXXXXX")
J=
for candidate in /proc/fs/jbd2/"${DEV##*/}"-*/delta; do
    if [[ -f $candidate ]]; then J=${candidate%/delta}; break; fi
done
[[ -n $J ]] || { echo "No delta proc file for $DEV" >&2; exit 1; }
majmin=$(lsblk -dnr -o MAJ:MIN "$DEV")
IFS=: read -r major minor <<< "$majmin"
encoded=$(( (major << 20) | minor ))
mkdir "$T"
echo 0 > "$T/tracing_on"
echo 512 > "$T/buffer_size_kb"
for event in jbd2_run_stats jbd2_delta_commit; do
    echo "dev == $encoded" > "$T/events/jbd2/$event/filter"
    echo 1 > "$T/events/jbd2/$event/enable"
done
sync -f "$MNT"
started=$(date -Is)
echo reset > "$J/delta"
echo 1 > "$T/tracing_on"

# 1. small files + fsync (fsync_bm style)
"$HERE/bench/bin/fsync_bm" "$D" 400 4096 1 >/dev/null
# 2. directories, renames, deletes (dir blocks: new pre-image; revokes)
for i in $(seq 1 200); do mkdir -p "$D/x$i/y"; echo "$i" > "$D/x$i/y/f"; done
for i in $(seq 1 200); do mv "$D/x$i" "$D/z$i"; done
rm -rf "$D"/z*
# 3. big fragmented files -> extent tree blocks, then delete -> revokes
for i in 1 2 3; do
  for k in $(seq 0 2 400); do dd if=/dev/zero of="$D/big$i" bs=4k count=1 seek=$k conv=notrunc status=none; done
done
sync -f "$D"; truncate -s 100k "$D/big1"; rm -f "$D/big2" "$D/big3"
workers=()
# 4. concurrent writers + fsync loop: running transaction modifies buffers being committed
( for k in $(seq 1 300); do echo "$k" > "$D/c_a_$k"; done ) & workers+=("$!")
( for k in $(seq 1 300); do touch "$D/c_b_$k"; sync -f "$D" ; done ) & workers+=("$!")
( for k in $(seq 1 300); do echo "$k" >> "$D/log"; sync "$D/log"; done ) & workers+=("$!")
for pid in "${workers[@]}"; do wait "$pid"; done
rm -rf "$D"/c_*; sync -f "$D"
# 5. 8 writers in one directory while commits are forced: the running transaction gets write
#    access to buffers (inode table, bitmaps, directory) that the committing transaction has
#    not logged yet, which makes jbd2 freeze them (b_frozen_data path)
mkdir "$D/s"
workers=()
for w in 1 2 3 4 5 6 7 8; do ( for k in $(seq 1 3000); do : > "$D/s/w${w}_$k"; done ) & workers+=("$!"); done
( for k in $(seq 1 300); do sync -f "$D"; done ) & workers+=("$!")
for pid in "${workers[@]}"; do wait "$pid"; done
rm -rf "$D/s"; sync -f "$D"
echo 0 > "$T/tracing_on"

status=0
{
    echo "== test-delta $(date -Is) $(uname -a) device=$DEV major_minor=$majmin"
    cat "$J/delta"
    echo "-- checks"
    python3 - "$J/delta" "$T/trace" <<'PYTEST' || status=1
from pathlib import Path
import re
import sys

stats = dict((key, int(value)) for key, value in
             (line.split() for line in Path(sys.argv[1]).read_text().splitlines()))
trace = Path(sys.argv[2]).read_text()
standard, delta = {}, {}
duplicate = False
valid_delta = True
for line in trace.splitlines():
    event = re.search(r"jbd2_(run_stats|delta_commit): dev \d+,\d+ tid (\d+) (.*)", line)
    if not event:
        continue
    kind, tid, fields = event.groups()
    values = {name: int(value) for name, value in re.findall(r"(\w+) (\d+)", fields)}
    if kind == "run_stats":
        duplicate |= tid in standard
        standard[tid] = values["blocks_logged"]
    else:
        duplicate |= tid in delta
        delta[tid] = sum(values[name] for name in ("meta", "desc", "revoke_blocks", "commit"))
        valid_delta &= values["meta"] == sum(values[name] for name in ("known", "new", "nopre"))
        valid_delta &= values["frozen"] <= values["meta"]
        valid_delta &= values["revoke_bytes"] in (4 * values["revoke_records"], 8 * values["revoke_records"])
        valid_delta &= values["changed"] <= values["known"] * values["bs"]
        valid_delta &= values["new_nonzero"] <= values["new"] * values["bs"]

entries = re.search(r"entries-in-buffer/entries-written:\s*(\d+)/(\d+)", trace)
checks = {
    "capture enabled": stats["capture"] == 1,
    "logged byte accounting": stats["logged_bytes"] == stats["blocksize"] * sum(
        stats[name] for name in ("meta_blocks", "desc_blocks", "revoke_blocks", "commit_blocks")),
    "needed byte accounting": stats["needed_bytes"] == (
        stats["known_changed_bytes"] + stats["new_nonzero_bytes"]
        + stats["nopre_blocks"] * stats["blocksize"] + stats["revoke_record_bytes"]),
    "meta == known+new+nopre": stats["meta_blocks"] == sum(stats[name] for name in
        ("known_blocks", "new_blocks", "nopre_blocks")),
    "pre_nomem == 0": stats["pre_nomem"] == 0,
    "per-tx delta invariants": valid_delta and bool(delta),
    "per-tx logged blocks match jbd2_run_stats": (
        not duplicate and bool(standard) and standard == delta
        and len(delta) == stats["transactions"]
        and entries is not None and entries[1] == entries[2]
    ),
}
print(f"transactions traced: run_stats {len(standard)}, delta_commit {len(delta)}")
for name, passed in checks.items():
    print(f"{name}: {'OK' if passed else 'FAIL'}")
for key in ("frozen_blocks", "new_blocks", "revoke_records", "nopre_blocks", "pre_nomem"):
    print(f"path {key}: {'COVERED' if stats[key] else 'NOT COVERED'} ({stats[key]})")
sys.exit(0 if all(checks.values()) else 1)
PYTEST
    if [[ $OUT != /dev/stdout ]]; then cp -- "$T/trace" "$OUT.trace.txt"; fi
    if dmesg --since "$started" > "$TMP/dmesg"; then
        if grep -Ei 'WARNING|BUG:|KASAN|possible .*deadlock|circular locking' "$TMP/dmesg"; then
            echo "dmesg: FAIL"
            status=1
        else
            echo "dmesg: OK"
        fi
        if [[ $OUT != /dev/stdout ]]; then cp -- "$TMP/dmesg" "$OUT.dmesg.txt"; fi
    else
        echo "dmesg: NOT CHECKED"
        status=1
    fi
    if [[ -r /proc/lockdep_stats ]]; then
        if grep -qE "debug_locks: +1" /proc/lockdep_stats; then echo "lockdep active: OK"
        else echo "lockdep active: FAIL"; status=1; fi
    fi
    KMEMLEAK=/sys/kernel/debug/kmemleak
    if [[ -w $KMEMLEAK ]]; then
        rm -rf -- "$D"
        D=
        umount "$MNT"
        mounted=0
        echo scan > "$KMEMLEAK"
        sleep 5
        echo scan > "$KMEMLEAK"
        if grep -q . "$KMEMLEAK"; then
            echo "kmemleak: REVIEW system-wide candidates"
            if [[ $OUT != /dev/stdout ]]; then cat "$KMEMLEAK" > "$OUT.kmemleak.txt"; fi
            status=1
        else
            echo "kmemleak: OK"
        fi
    else
        echo "kmemleak: NOT CHECKED"
    fi
} > "$TMP/report"
if [[ $OUT == /dev/stdout ]]; then cat "$TMP/report"; else tee "$OUT" < "$TMP/report"; fi
exit "$status"
