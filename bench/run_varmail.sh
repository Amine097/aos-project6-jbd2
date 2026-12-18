#!/usr/bin/env bash
# example usage: bench/run_varmail.sh -d /dev/vda -w fast-commit-atc-2024/workloads/varmail_1.f -n varmail1 -o results/varmail1_patched_v1.txt
set -euo pipefail

usage() {
    echo "Usage: $0 -d <dev> -w <workload.f> -n <label> [-o <out_file>]" >&2
    exit 1
}

DEV=""
WORKLOAD=""
LABEL=""
OUT=""

while getopts "d:w:n:o:" opt; do
    case "$opt" in
        d) DEV="$OPTARG" ;;
        w) WORKLOAD="$OPTARG" ;;
        n) LABEL="$OPTARG" ;;
        o) OUT="$OPTARG" ;;
        *) usage ;;
    esac
done

[[ -n "$DEV" && -n "$WORKLOAD" && -n "$LABEL" ]] || usage

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
FB_BIN="${FILEBENCH_BIN:-$REPO_ROOT/fast-commit-atc-2024/benchmarks/filebench/filebench}"
[[ -x "$FB_BIN" ]] || { echo "filebench binary not found at $FB_BIN" >&2; exit 1; }
[[ -f "$WORKLOAD" ]] || { echo "workload file not found: $WORKLOAD" >&2; exit 1; }

if [[ -z "$OUT" ]]; then
    OUT="$REPO_ROOT/results/${LABEL}_patched_v1.txt"
fi
mkdir -p "$(dirname "$OUT")"

DEV_BASE="$(basename "$DEV")"
MNT="/tmp/aos-varmail-mnt"
TMP_WF="/tmp/aos-varmail-work.f"

sysctl -w kernel.randomize_va_space=0 >/dev/null 2>&1 || true

mkdir -p "$MNT"
mountpoint -q "$MNT" && umount "$MNT"
mount -t ext4 -o data=ordered "$DEV" "$MNT"

sed -E "s|^set \\\$dir=.*|set \\\$dir=${MNT}|" "$WORKLOAD" > "$TMP_WF"

JBD2_DIR="/proc/fs/jbd2/${DEV_BASE}-8"
if [[ ! -d "$JBD2_DIR" ]]; then
    JBD2_DIR="$(echo /proc/fs/jbd2/"${DEV_BASE}"-* | awk '{print $1}')"
fi

{
    echo "== varmail label=$LABEL workload=$(basename "$WORKLOAD") dev=$DEV $(date -Iseconds) =="
    echo "kernel: $(cat /proc/version)"
    echo "cpu: $(grep -m1 'model name' /proc/cpuinfo | cut -d: -f2- | xargs), $(grep -c '^processor' /proc/cpuinfo) CPUs, $(awk '/MemTotal/ {print $2, $3}' /proc/meminfo)"
    echo "mount: $(grep " $MNT " /proc/mounts)"
    tune2fs -l "$DEV" 2>/dev/null | grep -i "Filesystem features:" || true

    echo "-- jbd2 before"
    [[ -r "$JBD2_DIR/info" ]] && cat "$JBD2_DIR/info"

    START_NS="$(date +%s%N)"
    "$FB_BIN" -f "$TMP_WF"
    END_NS="$(date +%s%N)"
    ELAPSED_S="$(awk "BEGIN { printf \"%.6f\", ($END_NS - $START_NS) / 1e9 }")"

    echo "wall_time_seconds: $ELAPSED_S"
    echo "-- jbd2 after"
    [[ -r "$JBD2_DIR/info" ]] && cat "$JBD2_DIR/info"

    if [[ -r "$JBD2_DIR/delta" ]]; then
        echo "-- jbd2 delta"
        cat "$JBD2_DIR/delta"
    fi
} | tee "$OUT"

rm -f "$TMP_WF"
umount "$MNT"
