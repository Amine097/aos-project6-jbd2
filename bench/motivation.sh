#!/bin/bash
# Motivational experiments (Part 1 of the grading): what an UNMODIFIED kernel's journal does for
# fsync_bm (3 fsync frequencies) and varmail (1 and 10 threads), with and without fast commit.
# One fresh ext4 per run. jbd2 is observed with scripts/jbd2-motivation.bt (tracepoints + kprobes).
# Run as root in the guest (vng or VM), on a dedicated test device: it is REFORMATTED.
#
# Usage: bench/motivation.sh -d <dev> -o <outdir> [-r <reps>] [-F] [-w "<workloads>"]
#   -F  format with -O fast_commit (ATC '24 comparison); default: no fast_commit
#   -w  subset of: f1 f10 f100 varmail1 varmail10 (default: all)
# Each run writes <outdir>/<workload>_<fc|nofc>_r<i>.{trace,txt}.
set -euo pipefail
die() { echo "error: $*" >&2; exit 1; }
ROOT=$(cd "$(dirname "$0")/.." && pwd)
DEV='' OUT='' REPS=3 FC=0 WL="f1 f10 f100 varmail1 varmail10"
while getopts 'd:o:r:Fw:' o; do
    case $o in d) DEV=$OPTARG ;; o) OUT=$OPTARG ;; r) REPS=$OPTARG ;; F) FC=1 ;; w) WL=$OPTARG ;; *) die "bad option" ;; esac
done
[[ -n $DEV && -n $OUT ]] || die "usage: $0 -d <dev> -o <outdir>"
[[ $(id -u) == 0 ]] || die "must run as root"
RDEV=$(readlink -e -- "$DEV"); [[ -b $RDEV ]] || die "$DEV is not a block device"
grep -q "^$RDEV " /proc/mounts && die "$RDEV is mounted"
command -v bpftrace >/dev/null || die "bpftrace missing"
BM=$ROOT/bench/bin/fsync_bm; FB=$ROOT/fast-commit-atc-2024/benchmarks/filebench/filebench
[[ -x $BM && -x $FB ]] || die "fsync_bm or filebench missing"
IFS=: read -r maj min < <(lsblk -dnr -o MAJ:MIN "$RDEV"); ENC=$(( (maj << 20) | min ))
MNT=/tmp/aos-motiv; mkdir -p "$MNT" "$OUT"
tag=$([[ $FC == 1 ]] && echo fc || echo nofc)
sysctl -w kernel.randomize_va_space=0 >/dev/null 2>&1 || :

run_one() {  # $1 = workload, $2 = rep
    local w=$1 r=$2 base="$OUT/${1}_${tag}_r$2" bt
    if [[ $FC == 1 ]]; then mkfs.ext4 -F -q -O fast_commit "$RDEV"; else mkfs.ext4 -F -q "$RDEV"; fi
    mount -t ext4 -o data=ordered "$RDEV" "$MNT"
    # trace to the guest's own /tmp, copied at the end: writing it live to a shared host folder
    # (virtiofs under vng) stalled some fast-commit runs at f=100
    bpftrace "${BT:-$ROOT/scripts/jbd2-motivation.bt}" "$ENC" > /tmp/aos-motiv.trace 2>&1 & bt=$!
    sleep 3   # let bpftrace attach
    local t0 t1; t0=$(date +%s%N)
    {
        echo "== motivation workload=$w rep=$r fast_commit=$FC $(date -Iseconds)"
        echo "kernel: $(uname -r) | $(grep -c ^processor /proc/cpuinfo) CPUs | $(awk '/MemTotal/{print $2" kB"}' /proc/meminfo)"
        tune2fs -l "$RDEV" | grep -i 'features:'
        case $w in
            f1|f10|f100) f=${w#f}; mkdir "$MNT/bm"; "$BM" "$MNT/bm" $((2000 * f)) 4096 "$f" ;;
            varmail1|varmail10)
                sed -E "s|^set \\\$dir=.*|set \\\$dir=$MNT|" "$ROOT/fast-commit-atc-2024/workloads/varmail_${w#varmail}.f" > /tmp/aos-motiv.f
                "$FB" -f /tmp/aos-motiv.f ;;
            *) die "unknown workload $w" ;;
        esac
    } > "$base.txt" 2>&1
    sync -f "$MNT/." ; t1=$(date +%s%N)
    echo "wall_s=$(( (t1 - t0) / 1000000 ))e-3" >> "$base.txt"
    [[ -r /proc/fs/ext4/$(basename "$RDEV")/fc_info ]] && { echo "-- fc_info"; cat "/proc/fs/ext4/$(basename "$RDEV")/fc_info"; } >> "$base.txt"
    kill -INT "$bt"; wait "$bt" || :
    cp /tmp/aos-motiv.trace "$base.trace"
    umount "$MNT"
    echo "done $w r$r: $(grep -c '^R ' "$base.trace") jbd2 commits, $(grep -c '^F ' "$base.trace") fast commits"
}

for w in $WL; do for r in $(seq 1 "$REPS"); do run_one "$w" "$r"; done; done
