#!/usr/bin/env bash
# Repeated fsync_bm perturbation measurements on ONE fixed measurement machine.
# Uses GNU time for wall/user/system/RSS and optional system-wide memory samples.
# This script measures benchmark process RSS, NOT peak kernel instrumentation RAM.
# Run the identical arguments on vanilla and patched kernels, separately.
# Usage: sudo bench/measure-overhead.sh -d /dev/sdb -k vanilla -r 5
set -euo pipefail
ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
# shellcheck source=scripts/part2-device-safe.sh
source "$ROOT/scripts/part2-device-safe.sh"
DEV=
LABEL=
REPEATS=5
N=2000
SIZE=4096
FREQ=1
BASELINE_CSV=
DRY=0
usage() {
    cat <<USAGE
Usage: sudo $0 -d <nonroot-ext4-device> -k <vanilla|patched-tag> [-r repetitions>=5] [-n N] [-s size] [-f freq] [-b vanilla.csv] [-D]
  -b optional baseline CSV from a vanilla run (compare medians).
  -D dry-run checks only (no workload).
  Times only the fsync_bm process via GNU time (wall/user/sys/RSS).
  Repeat on the SAME measurement machine and same VM config for both kernels.
  N=2000 creates 1000 files because the artifact's loop increments twice.
  Benchmark's internal "total time" is process CPU time, NOT wall-clock time.
USAGE
}
while getopts ':d:k:r:n:s:f:b:Dh' opt; do
    case "$opt" in
        d) DEV=$OPTARG ;;
        k) LABEL=$OPTARG ;;
        r) REPEATS=$OPTARG ;;
        n) N=$OPTARG ;;
        s) SIZE=$OPTARG ;;
        f) FREQ=$OPTARG ;;
        b) BASELINE_CSV=$OPTARG ;;
        D) DRY=1 ;;
        h) usage; exit 0 ;;
        *) usage >&2; exit 2 ;;
    esac
done
[[ -n $DEV && -n $LABEL && $LABEL =~ ^[a-zA-Z0-9_-]+$ ]] || { usage >&2; exit 2; }
for val in "$REPEATS" "$N" "$SIZE" "$FREQ"; do
    [[ $val =~ ^[1-9][0-9]*$ ]] || { echo "All numeric arguments must be positive integers" >&2; exit 2; }
done
(( REPEATS >= 5 )) || { echo "The README requires at least five timing repetitions" >&2; exit 2; }
[[ -b "$DEV" ]] || { echo "Not a block device: $DEV" >&2; exit 1; }
if [[ -n $BASELINE_CSV ]]; then
    BASELINE_CSV=$(realpath -e -- "$BASELINE_CSV")
fi
DEV=$(readlink -e -- "$DEV")
part2_check_device "$DEV"
features=$(part2_check_ext4 "$DEV")
[[ -x "$ROOT/bench/run_fsync.sh" ]] || { echo "Missing bench/run_fsync.sh" >&2; exit 1; }
[[ -x /usr/bin/time ]] || { echo "Install the 'time' package" >&2; exit 1; }
if (( DRY )); then
    printf 'Dry run passed: device=%s, label=%s, repeats=%s, N=%s, size=%s, freq=%s\n' \
        "$DEV" "$LABEL" "$REPEATS" "$N" "$SIZE" "$FREQ"
    exit 0
fi
(( EUID == 0 )) || { echo "Run with sudo" >&2; exit 1; }
OUT="$ROOT/results/perturbation/$LABEL"
mkdir -p "$OUT"
STAMP=$(date -u +%Y%m%dT%H%M%S%NZ)
PREFIX="$OUT/${STAMP}_n${N}_s${SIZE}_f${FREQ}"
{
    echo "start=$(date -Is)"
    echo "kernel=$(uname -r)"
    echo "kernel_build=$(uname -v)"
    echo "label=$LABEL"
    echo "device=$DEV"
    echo "device_uuid=$(blkid -p -o value -s UUID "$DEV")"
    echo "repeats=$REPEATS"
    echo "N=$N size=$SIZE freq=$FREQ"
    echo "cpu=$(grep -m1 'model name' /proc/cpuinfo || :)"
    echo "vcpus=$(nproc)"
    echo "vm=$(systemd-detect-virt || :)"
    echo "machine=$(sha256sum /etc/machine-id | cut -d' ' -f1)"
    echo "memtotal=$(grep '^MemTotal:' /proc/meminfo || :)"
    echo "root_repo_commit=$(git -C "$ROOT" -c safe.directory="$ROOT" rev-parse HEAD)"
    config="/boot/config-$(uname -r)"
    if [[ -r $config ]]; then
        echo "installed_config_sha256=$(sha256sum "$config" | cut -d' ' -f1)"
    fi
    echo "binary_sha256=$(sha256sum "$ROOT/bench/bin/fsync_bm" | cut -d' ' -f1)"
    echo "mount_options=data=ordered"
    echo "filesystem_features=$features"
    echo "timing_scope=fsync_bm_only"
} > "${PREFIX}.metadata.txt"
CSV="${PREFIX}.runs.csv"
printf 'run,exit_code,wall_seconds,user_seconds,sys_seconds,max_rss_kib,commit_ewma_us,fsyncs,fsyncs_per_second,pre_copies,pre_nomem,blocksize\n' > "$CSV"
period=$FREQ
if (( FREQ % 2 == 0 )); then period=$((FREQ / 2)); fi
expected_fsyncs=$((2 * ((N - 1) / (2 * period) + 1)))
for ((i=1; i<=REPEATS; i++)); do
    RUN="${PREFIX}_run${i}"
    echo "== run $i/$REPEATS =="
    status=0
    AOS_TIME_LOG="${RUN}.time.txt" "$ROOT/bench/run_fsync.sh" -d "$DEV" "$N" "$SIZE" "$FREQ" \
        "${RUN}.benchmark.txt" > "${RUN}.runner.txt" 2>&1 || status=$?
    wall='' user='' sys='' rss=''
    if [[ -s ${RUN}.time.txt ]]; then
        IFS=, read -r wall user sys rss < <(tail -n 1 "${RUN}.time.txt")
    fi
    fsyncs=$(awk '/fsyncs issued/ {print $1; exit}' "${RUN}.runner.txt")
    if (( status == 0 )) && [[ $fsyncs != "$expected_fsyncs" ]]; then
        echo "Unexpected fsync count: ${fsyncs:-missing} (expected $expected_fsyncs)" >&2
        status=1
    fi
    last_commit=$(awk '/average transaction commit time/ {v=$1+0} END {if (v) print v}' "${RUN}.runner.txt")
    read -r copies nomem blocksize < <(awk '
        $1=="pre_copies" {c=$2}
        $1=="pre_nomem" {n=$2}
        $1=="blocksize" {b=$2}
        END {print c+0,n+0,b+0}
    ' "${RUN}.runner.txt")
    rate=$(awk -v n="$fsyncs" -v s="$wall" 'BEGIN {if (s+0>0 && n>0) printf "%.3f", n/s}')
    printf '%s\n' "$i,$status,$wall,$user,$sys,$rss,$last_commit,$fsyncs,$rate,$copies,$nomem,$blocksize" >> "$CSV"
    if (( status != 0 )); then
        echo "Benchmark failed on run $i; inspect ${RUN}.runner.txt" >&2
        exit "$status"
    fi
done
audit=(python3 "$ROOT/scripts/part2-audit.py" --repo "$ROOT" --timing-csv "$CSV")
if [[ -n $BASELINE_CSV ]]; then
    audit+=(--vanilla-csv "$BASELINE_CSV" --patched-csv "$CSV")
fi
"${audit[@]}"
printf 'CSV results: %s\n' "$CSV"
