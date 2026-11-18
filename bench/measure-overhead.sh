#!/usr/bin/env bash
# Repeated fsync_bm perturbation measurements on ONE fixed measurement machine.
# Uses GNU time for wall/user/system/RSS and optional system-wide memory samples.
# This script measures benchmark process RSS, NOT peak kernel instrumentation RAM.
# Run the identical arguments on vanilla and patched kernels, separately.
# Usage: sudo bench/measure-overhead.sh -d /dev/sdb -k vanilla -r 5
set -euo pipefail
ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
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
  Runs fsync_bm via bench/run_fsync.sh and saves GNU time (wall/user/sys/RSS).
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
[[ $(blkid -o value -s TYPE "$DEV" 2>/dev/null || :) == ext4 ]] || {
    echo "Device should already have an ext4 filesystem." >&2; exit 1;
}
root_source=$(findmnt -n -o SOURCE /)
root_parent=$(lsblk -spno NAME "$root_source" 2>/dev/null | tail -1 || :)
test_parent=$(lsblk -spno NAME "$DEV" 2>/dev/null | tail -1 || :)
[[ -n $root_parent && -n $test_parent && "$root_parent" != "$test_parent" ]] || {
    echo "REFUSING to run on OS disk." >&2; exit 1;
}
[[ -x "$ROOT/bench/run_fsync.sh" ]] || { echo "Missing bench/run_fsync.sh" >&2; exit 1; }
[[ -x /usr/bin/time ]] || { echo "Install the 'time' package" >&2; exit 1; }
if (( DRY )); then
    printf 'Dry run passed: device=%s, label=%s, repeats=%s, N=%s, size=%s, freq=%s\n' \
        "$DEV" "$LABEL" "$REPEATS" "$N" "$SIZE" "$FREQ"
    exit 0
fi
(( EUID == 0 )) || { echo "Run with sudo" >&2; exit 1; }
if findmnt -rn -S "$DEV" >/dev/null; then
    echo "Refusing mounted test disk; unmount first" >&2; exit 1
fi
OUT="$ROOT/results/perturbation/$LABEL"
mkdir -p "$OUT"
STAMP=$(date -u +%Y%m%dT%H%M%SZ)
PREFIX="$OUT/${STAMP}_n${N}_s${SIZE}_f${FREQ}"
{
    echo "start=$(date -Is)"
    echo "kernel=$(uname -r)"
    echo "label=$LABEL"
    echo "device=$DEV"
    echo "repeats=$REPEATS"
    echo "N=$N size=$SIZE freq=$FREQ"
    echo "cpu=$(grep -m1 'model name' /proc/cpuinfo || :)"
    echo "memtotal=$(grep '^MemTotal:' /proc/meminfo || :)"
    echo "root_repo_commit=$(git -C "$ROOT" rev-parse HEAD 2>/dev/null || echo unknown)"
    echo "NOTE: wall/user/sys/peak RSS are GNU time metrics; RSS is NOT kernel buffer memory."
} > "${PREFIX}.metadata.txt"
CSV="${PREFIX}.runs.csv"
printf 'run,exit_code,wall_seconds,user_seconds,sys_seconds,max_rss_kib,commit_average_us,fsyncs,fsyncs_per_second,sunreclaim_delta_kib\n' > "$CSV"
for ((i=1; i<=REPEATS; i++)); do
    RUN="${PREFIX}_run${i}"
    echo "== run $i/$REPEATS =="
    sunreclaim_before=$(awk '$1 == "SUnreclaim:" {print $2}' /proc/meminfo)
    set +e
    LC_ALL=C /usr/bin/time -v -o "${RUN}.time.txt" \
        "$ROOT/bench/run_fsync.sh" -d "$DEV" "$N" "$SIZE" "$FREQ" "${RUN}.benchmark.txt"
    status=$?
    set -e
    sunreclaim_after=$(awk '$1 == "SUnreclaim:" {print $2}' /proc/meminfo)
    # GNU time wall clock is H:MM:SS or M:SS; normalize with Python stdlib.
    wall=$(awk -F: '/Elapsed \(wall clock\) time/{sub(/^[ \t]+/,"",$NF); print $0}' "${RUN}.time.txt" | sed 's/.*: //')
    user=$(awk -F: '/User time \(seconds\)/{gsub(/[ \t]/,"",$2);print $2}' "${RUN}.time.txt")
    sys=$(awk -F: '/System time \(seconds\)/{gsub(/[ \t]/,"",$2);print $2}' "${RUN}.time.txt")
    rss=$(awk -F: '/Maximum resident set size/{gsub(/[ \t]/,"",$2);print $2}' "${RUN}.time.txt")
    last_commit=$(awk '/average transaction commit time/{v=$1} END{print v+0}' "${RUN}.benchmark.txt" 2>/dev/null || echo 0)
    fsyncs=$(awk '/fsyncs issued/{n=$1} END{print n+0}' "${RUN}.benchmark.txt" 2>/dev/null || echo 0)
    wall_s=$(python3 - "$wall" <<'PY'
import sys
try:
    parts = [float(x) for x in sys.argv[1].split(':')]
    total = 0.0
    for part in parts:
        total = 60 * total + part
    print(f'{total:.6f}')
except (ValueError, IndexError):
    print('nan')
PY
)
    rate=$(python3 - "$fsyncs" "$wall_s" <<'RATEPY'
import sys
try:
    n, sec = float(sys.argv[1]), float(sys.argv[2])
    print(f'{n / sec:.3f}' if sec > 0 else 'nan')
except ValueError:
    print('nan')
RATEPY
)
    printf '%d,%d,%s,%s,%s,%s,%s,%s,%s,%d\n' "$i" "$status" "$wall_s" "${user:-nan}" "${sys:-nan}" "${rss:-nan}" "$last_commit" "$fsyncs" "$rate" "$((sunreclaim_after - sunreclaim_before))" >> "$CSV"
    if (( status != 0 )); then
        echo "Benchmark failed on run $i; inspect ${RUN}.benchmark.txt" >&2
        exit "$status"
    fi
done
python3 - "$CSV" "$BASELINE_CSV" <<'PY'
import csv, statistics, sys
with open(sys.argv[1], newline='', encoding='utf-8') as f:
    rows = list(csv.DictReader(f))
for key in ('wall_seconds', 'user_seconds', 'sys_seconds', 'max_rss_kib', 'commit_average_us', 'fsyncs_per_second', 'sunreclaim_delta_kib'):
    values = [float(r[key]) for r in rows]
    print(f'{key}: median={statistics.median(values):.3f} '
          f'min={min(values):.3f} max={max(values):.3f}')
print('Compare these metrics against runs with identical parameters on the other kernel.')
print('Commit average comes from /proc/fs/jbd2 (cumulative since journal start).')
print('SUnreclaim delta is system-wide and noisy, NOT attributable kernel peak memory.')
if sys.argv[2]:
    with open(sys.argv[2], newline='', encoding='utf-8') as f:
        base = list(csv.DictReader(f))
    for key in ('wall_seconds', 'user_seconds', 'sys_seconds', 'commit_average_us', 'fsyncs_per_second'):
        a = statistics.median(float(r[key]) for r in rows)
        b = statistics.median(float(r[key]) for r in base)
        if b:
            print(f'{key}: median change vs vanilla = {100 * (a/b - 1):+.2f}%')
PY
printf 'CSV results: %s\n' "$CSV"
