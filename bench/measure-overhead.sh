#!/usr/bin/env bash
# Perturbation of the delta capture: the SAME patched kernel with
# /sys/module/jbd2/parameters/delta_stats = 1 (capture on) and = 0 (capture off),
# on one machine, fsync_bm at several fsync frequencies.
#
# Every run starts from a fresh filesystem (scripts/mkdisk.sh, which ERASES the device)
# and dropped caches. On and off runs are interleaved, and their order alternates from
# one repetition to the next, so slow drift of the machine hits both modes equally.
#
# Per run it records: wall/user/sys time and max RSS of fsync_bm (GNU time), the
# benchmark's own wall time, the fsync count, the number of jbd2 commits and their
# duration (jbd2_start_commit -> jbd2_end_commit, tracefs timestamps, only while
# fsync_bm runs), the peak growth of used kernel memory (MemTotal - MemAvailable,
# sampled every 50 ms) and the delta counters (pre-image copies, logged/needed bytes).
#
# Needs the corrected fsync_bm (bench/fsync_bm.c, built by scripts/setup-bench.sh):
# one file per loop iteration, fsync before and after the write of every FREQ-th file,
# i.e. 2*ceil(N/FREQ) fsyncs. The original artifact binary (double increment) is refused.
#
# Usage: sudo bench/measure-overhead.sh -d <dev> [-r reps] [-f "1 10 100"] [-n N] [-s size] [-o outdir] [-y]
#   -d  dedicated test block device (vng: /dev/vda, VM: e.g. /dev/sdb1). Never the root disk.
#       It is reformatted before every run.
#   -r  repetitions per (frequency, mode), at least 5 (default 5)
#   -f  fsync frequencies (default "1 10 100")
#   -n  number of files; default 2000*FREQ, so every frequency issues 4000 fsyncs
#   -s  file size in bytes (default 4096)
#   -o  output directory (default results/perturbation/<UTC timestamp>)
#   -y  do not ask before erasing the device
# Then: python3 scripts/perturbation-summary.py <outdir>/runs.csv
set -euo pipefail
ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
# shellcheck source=scripts/part2-device-safe.sh
source "$ROOT/scripts/part2-device-safe.sh"
die() { echo "error: $*" >&2; exit 1; }
usage() { sed -n '20,29p' "$0" >&2; exit 2; }

DEV='' REPEATS=5 FREQS="1 10 100" FIXED_N='' SIZE=4096 OUT='' YES=0
while getopts ':d:r:f:n:s:o:yh' opt; do
    case $opt in
        d) DEV=$OPTARG ;;
        r) REPEATS=$OPTARG ;;
        f) FREQS=$OPTARG ;;
        n) FIXED_N=$OPTARG ;;
        s) SIZE=$OPTARG ;;
        o) OUT=$OPTARG ;;
        y) YES=1 ;;
        *) usage ;;
    esac
done
[[ -n $DEV ]] || usage
read -r -a FREQ_LIST <<< "$FREQS"
for v in "$REPEATS" "$SIZE" ${FIXED_N:+"$FIXED_N"} "${FREQ_LIST[@]}"; do
    [[ $v =~ ^[1-9][0-9]*$ ]] || die "numeric arguments must be positive integers: '$v'"
done
(( ${#FREQ_LIST[@]} )) || die "no fsync frequency given"
(( REPEATS >= 5 )) || die "at least 5 repetitions per mode"

(( EUID == 0 )) || die "must run as root"
PARAM=/sys/module/jbd2/parameters/delta_stats
[[ -w $PARAM ]] || die "$PARAM missing: boot the patched kernel (CONFIG_JBD2_DELTA_STATS=y)"
BM=$ROOT/bench/bin/fsync_bm
[[ -x $BM ]] || die "$BM not found (scripts/setup-bench.sh)"
[[ -x /usr/bin/time ]] || die "install GNU time (/usr/bin/time)"
command -v gawk >/dev/null || die "install gawk"
TRACEFS=/sys/kernel/tracing
mountpoint -q "$TRACEFS" || die "mount tracefs at $TRACEFS"
[[ -d $TRACEFS/events/jbd2/jbd2_start_commit ]] || die "jbd2 tracepoints unavailable"

DEV=$(readlink -e -- "$DEV") || die "no such device"
[[ -b $DEV ]] || die "$DEV is not a block device"
part2_check_device "$DEV"

# The original artifact fsync_bm increments its loop counter twice; check which one
# this is in a throw-away temporary directory before erasing anything.
probe=$(mktemp -d)
probe_out=$("$BM" "$probe" 10 1 1) || die "$BM failed on a test directory: $probe_out"
rm -rf -- "$probe"
probe_fsyncs=$(awk '/fsyncs issued/ {print $1; exit}' <<< "$probe_out")
[[ $probe_fsyncs == 20 ]] ||
    die "$BM issued ${probe_fsyncs:-?} fsyncs for N=10 f=1 (expected 20): rebuild the corrected fsync_bm with scripts/setup-bench.sh"

if (( ! YES )); then
    lsblk "$DEV"
    read -r -p "Reformat $DEV before each of the runs? Type 'yes': " ans
    [[ $ans == yes ]] || die "aborted"
fi

OUT=${OUT:-$ROOT/results/perturbation/$(date -u +%Y%m%dT%H%M%SZ)}
mkdir -p "$OUT/runs"
majmin=$(lsblk -dnr -o MAJ:MIN "$DEV")
IFS=: read -r major minor <<< "$majmin"
encoded=$(( (major << 20) | minor ))

T=$TRACEFS/instances/aos-overhead-$$
orig_param=$(cat "$PARAM")
sampler=
cleanup() {
    local status=$?
    [[ -z $sampler ]] || kill "$sampler" 2>/dev/null || :
    if [[ -d $T ]]; then echo 0 > "$T/tracing_on" || :; rmdir "$T" || status=1; fi
    if [[ $orig_param == Y ]]; then echo 1 > "$PARAM"; else echo 0 > "$PARAM"; fi
    exit "$status"
}
trap cleanup EXIT
mkdir "$T"
echo 0 > "$T/tracing_on"
echo 4096 > "$T/buffer_size_kb"
for event in jbd2_start_commit jbd2_end_commit; do
    echo "dev == $encoded" > "$T/events/jbd2/$event/filter"
    echo 1 > "$T/events/jbd2/$event/enable"
done

{
    echo "start=$(date -Is)"
    echo "kernel=$(uname -r)"
    echo "kernel_build=$(uname -v)"
    echo "device=$DEV ($majmin)"
    echo "repeats=$REPEATS freqs=${FREQ_LIST[*]} size=$SIZE n=${FIXED_N:-2000*freq}"
    echo "cpu=$(grep -m1 'model name' /proc/cpuinfo | cut -d: -f2- | sed 's/^ *//') x$(nproc)"
    echo "virt=$(systemd-detect-virt 2>/dev/null || echo unknown)"
    echo "memtotal=$(awk '/^MemTotal:/ {print $2 " kB"}' /proc/meminfo)"
    echo "repo_commit=$(git -C "$ROOT" -c safe.directory="$ROOT" rev-parse HEAD 2>/dev/null || echo unknown)"
    echo "fsync_bm_sha256=$(sha256sum "$BM" | cut -d' ' -f1)"
    echo "mkfs=scripts/mkdisk.sh (ext4, ^fast_commit, no lazy init) before every run"
    echo "mount=data=ordered"
    echo "commit_latency=tracefs jbd2_start_commit -> jbd2_end_commit, while fsync_bm runs"
    echo "memory=peak (MemTotal - MemAvailable) minus value before the run, 50 ms samples"
} > "$OUT/metadata.txt"

CSV=$OUT/runs.csv
echo "freq,n,rep,capture,exit,wall_s,user_s,sys_s,max_rss_kib,bm_wall_s,fsyncs,fsyncs_per_s,commits,commit_mean_us,commit_p50_us,commit_p99_us,commit_max_us,mem_peak_delta_kib,pre_copies,pre_nomem,logged_bytes,needed_bytes" > "$CSV"

used_kib() { awk '/^MemTotal:/ {t=$2} /^MemAvailable:/ {a=$2} END {print t-a}' /proc/meminfo; }

run_one() {   # freq n rep capture
    local freq=$1 n=$2 rep=$3 cap=$4 tag status=0 base
    tag=$OUT/runs/f${freq}_r${rep}_cap${cap}
    AOS_YES=1 "$ROOT/scripts/mkdisk.sh" "$DEV" > "$tag.mkfs.txt" 2>&1
    echo "$cap" > "$PARAM"
    [[ $(cat "$PARAM") == "$([[ $cap == 1 ]] && echo Y || echo N)" ]] || die "could not set delta_stats=$cap"
    sync; echo 3 > /proc/sys/vm/drop_caches
    echo > "$T/trace"
    base=$(used_kib)
    ( peak=$base
      trap 'echo "$peak" > "$tag.mempeak"; exit 0' TERM
      while :; do u=$(used_kib); (( u > peak )) && peak=$u; sleep 0.05; done ) &
    sampler=$!
    AOS_TIME_LOG=$tag.time.txt AOS_TRACE_INSTANCE=$T \
        "$ROOT/bench/run_fsync.sh" -d "$DEV" "$n" "$SIZE" "$freq" "$tag.bench.txt" > /dev/null 2>&1 || status=$?
    kill -TERM "$sampler"; wait "$sampler" || :; sampler=
    cp "$T/trace" "$tag.trace.txt"

    local wall='' user='' sys='' rss='' bm_wall fsyncs expected rate mem lat delta
    [[ ! -s $tag.time.txt ]] || IFS=, read -r wall user sys rss < <(tail -n 1 "$tag.time.txt") || :
    read -r fsyncs bm_wall < <(awk '/fsyncs issued/ {print $1, $(NF-1); exit}' "$tag.bench.txt") || :
    expected=$(( 2 * ((n + freq - 1) / freq) ))
    if (( status == 0 )) && [[ ${fsyncs:-} != "$expected" ]]; then
        echo "f=$freq rep=$rep cap=$cap: ${fsyncs:-no} fsyncs, expected $expected" >&2
        status=1
    fi
    rate=$(awk -v n="${fsyncs:-0}" -v s="${bm_wall:-0}" 'BEGIN {if (s > 0) printf "%.1f", n / s}')
    mem=$(( $(cat "$tag.mempeak" 2>/dev/null || echo "$base") - base ))
    lat=$(gawk -f "$ROOT/scripts/commit-latency.awk" "$tag.trace.txt")
    delta=$(awk '/^-- jbd2 delta/ {on = 1} on && $1 ~ /^(pre_copies|pre_nomem|logged_bytes|needed_bytes)$/ {v[$1] = $2}
                 END {printf "%s,%s,%s,%s", v["pre_copies"], v["pre_nomem"], v["logged_bytes"], v["needed_bytes"]}' "$tag.bench.txt")
    echo "$freq,$n,$rep,$cap,$status,$wall,$user,$sys,$rss,$bm_wall,$fsyncs,$rate,$lat,$mem,$delta" >> "$CSV"
    printf 'f=%-4s rep=%s capture=%s  %ss  %s fsyncs  %s commits\n' "$freq" "$rep" "$cap" "${bm_wall:-?}" "${fsyncs:-?}" "${lat%%,*}"
    (( status == 0 )) || die "run failed, see $tag.bench.txt"
}

for freq in "${FREQ_LIST[@]}"; do
    n=${FIXED_N:-$(( 2000 * freq ))}
    for ((rep = 1; rep <= REPEATS; rep++)); do
        if (( rep % 2 )); then order=(1 0); else order=(0 1); fi
        for cap in "${order[@]}"; do run_one "$freq" "$n" "$rep" "$cap"; done
    done
done
echo "end=$(date -Is)" >> "$OUT/metadata.txt"
python3 "$ROOT/scripts/perturbation-summary.py" "$CSV" | tee "$OUT/summary.md"
