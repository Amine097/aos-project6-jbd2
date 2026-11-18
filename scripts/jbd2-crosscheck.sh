#!/usr/bin/env bash
# Compare standard jbd2 tracepoint transaction counts with /proc/fs/jbd2/*/info.
# Works on vanilla or patched kernels; relies on scripts/jbd2-stats.bt.
# Uses an ext4 test disk; only the temporary workload directory is removed.
# Usage: sudo scripts/jbd2-crosscheck.sh -d /dev/sdb [-n 200] [-s 4096] [-f 1] [-o results/jbd2-crosscheck]
set -euo pipefail

ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
DEV='' N=200 SIZE=4096 FREQ=1 OUT="$ROOT/results/correctness/jbd2-crosscheck_$(date -u +%Y%m%dT%H%M%SZ)"
MNT=/tmp/aos-crosscheck
usage() {
    echo "Usage: sudo $0 -d <dedicated-ext4-device> [-n N] [-s size] [-f freq] [-o output-prefix]" >&2
    exit 2
}
while getopts ':d:n:s:f:o:' opt; do
    case "$opt" in
        d) DEV=$OPTARG ;;
        n) N=$OPTARG ;;
        s) SIZE=$OPTARG ;;
        f) FREQ=$OPTARG ;;
        o) OUT=$OPTARG ;;
        *) usage ;;
    esac
done
[[ ${EUID} -eq 0 && -n "$DEV" ]] || usage
[[ $N =~ ^[1-9][0-9]*$ && $SIZE =~ ^[1-9][0-9]*$ && $FREQ =~ ^[1-9][0-9]*$ ]] || usage
[[ -b "$DEV" ]] || { echo "Not a block device: $DEV" >&2; exit 1; }
command -v bpftrace >/dev/null || { echo "Install bpftrace first" >&2; exit 1; }
command -v lsblk >/dev/null || { echo "Missing lsblk" >&2; exit 1; }
[[ -x "$ROOT/bench/bin/fsync_bm" ]] || { echo "Missing benchmark: run scripts/setup-bench.sh" >&2; exit 1; }
[[ -f "$ROOT/scripts/jbd2-stats.bt" ]] || { echo "Missing scripts/jbd2-stats.bt" >&2; exit 1; }
[[ $(blkid -o value -s TYPE "$DEV" 2>/dev/null || :) == ext4 ]] || {
    echo "Device must already contain ext4; do not format it implicitly." >&2; exit 1;
}
# Refuse the root filesystem and disks containing the root filesystem.
root_source=$(findmnt -n -o SOURCE /)
root_parent=$(lsblk -spno NAME "$root_source" 2>/dev/null | tail -1 || :)
test_parent=$(lsblk -spno NAME "$DEV" 2>/dev/null | tail -1 || :)
[[ -n "$root_parent" && -n "$test_parent" && "$root_parent" != "$test_parent" ]] || {
    echo "Refusing disk that may contain the root filesystem." >&2; exit 1;
}
if findmnt -rn -S "$DEV" >/dev/null; then
    echo "Device already mounted; unmount it before running." >&2; exit 1
fi

# Encode Linux dev_t as displayed by jbd2 tracepoints (major:minor).
majmin=$(lsblk -dn -o MAJ:MIN "$DEV" | tr -d '[:space:]')
IFS=: read -r major minor <<< "$majmin"
[[ $major =~ ^[0-9]+$ && $minor =~ ^[0-9]+$ ]] || { echo "Cannot derive major:minor" >&2; exit 1; }
encoded=$(( (major << 20) | minor ))
mkdir -p -- "$(dirname -- "$OUT")" "$MNT"
mounted=0
workdir=
cleanup() {
    if [[ -n "$workdir" && -d "$workdir" ]]; then rm -rf -- "$workdir"; fi
    if (( mounted )); then umount "$MNT" || echo "WARNING: could not unmount $MNT" >&2; fi
}
trap cleanup EXIT
mount -t ext4 -o data=ordered "$DEV" "$MNT"
mounted=1
workdir=$(mktemp -d "$MNT/jbd2-crosscheck.XXXXXXXX")
sync

J="/proc/fs/jbd2/$(basename -- "$(readlink -f -- "$DEV")")-"
info_file=
for candidate in "${J}"*/info; do
    [[ -f "$candidate" ]] && { info_file=$candidate; break; }
done
[[ -n "$info_file" ]] || { echo "Cannot locate journal info for $DEV" >&2; exit 1; }
cp -- "$info_file" "${OUT}.before.info"
{
    echo "kernel: $(uname -r)"
    echo "device: $DEV ($majmin / encoded=$encoded)"
    echo "benchmark: fsync_bm N=$N size=$SIZE freq=$FREQ"
    echo "time: $(date -Is)"
} > "${OUT}.metadata.txt"

# -c attaches the probes BEFORE executing the workload, so the capture window
# is substantially better aligned than starting/stopping bpftrace manually.
printf -v workload '%q ' "$ROOT/bench/bin/fsync_bm" "$workdir" "$N" "$SIZE" "$FREQ"
set +e
bpftrace -c "$workload" "$ROOT/scripts/jbd2-stats.bt" "$encoded" > "${OUT}.trace.txt" 2>&1
trace_status=$?
set -e
sync
cp -- "$info_file" "${OUT}.after.info"

before=$(awk '/^[[:space:]]*[0-9]+ transactions / {print $1; exit}' "${OUT}.before.info")
after=$(awk '/^[[:space:]]*[0-9]+ transactions / {print $1; exit}' "${OUT}.after.info")
traced=$(awk '/^@transactions: [0-9]+$/ {print $2; exit}' "${OUT}.trace.txt")
# /proc reports rounded cumulative averages, not the exact total per metric.
# For those fields we provide a rough comparison, not a pass/fail assertion.
for metric in handles blocks logged; do
    case "$metric" in
        handles) pattern='handles per transaction'; map='@handles:' ;;
        blocks) pattern='blocks per transaction'; map='@transaction_blocks:' ;;
        logged) pattern='logged blocks per transaction'; map='@logged_blocks:' ;;
    esac
    oldavg=$(awk -v p="$pattern" 'index($0,p)>0 {print $1;exit}' "${OUT}.before.info")
    newavg=$(awk -v p="$pattern" 'index($0,p)>0 {print $1;exit}' "${OUT}.after.info")
    traced_total=$(awk -v p="$map" '$1==p {print $2;exit}' "${OUT}.trace.txt")
    if [[ -n "$oldavg" && -n "$newavg" && -n "$traced_total" && -n "$before" && -n "$after" ]]; then
        printf '%s: approx_proc_delta=%d bpftrace_sum=%s (rounded cumulative averages)\n' \
          "$metric" "$((after*newavg-before*oldavg))" "$traced_total" >> "${OUT}.averages.txt"
    fi
done
{
    echo "kernel=$(uname -r)"
    echo "device=$DEV"
    echo "bpftrace_exit=$trace_status"
    echo "proc_before=${before:-unavailable}"
    echo "proc_after=${after:-unavailable}"
    echo "trace_transactions=${traced:-unavailable}"
    if [[ -n "$before" && -n "$after" && -n "$traced" ]]; then
        delta=$((after-before))
        echo "proc_transaction_delta=$delta"
        if (( delta == traced )); then
            echo "comparison=PASS (matching transaction counts)"
        else
            echo "comparison=CHECK (other journal activity or capture boundary; inspect TIDs)"
            echo "difference=$((traced-delta))"
        fi
    else
        echo "comparison=INCOMPLETE (inspect trace and info)"
    fi
    echo "Note: /proc averages are rounded and cumulative; the comparison of sums is approximate."
    [[ ! -f "${OUT}.averages.txt" ]] || cat "${OUT}.averages.txt"
} | tee "${OUT}.summary.txt"
if (( trace_status != 0 )); then
    echo "bpftrace failed. Details: ${OUT}.trace.txt" >&2
    exit "$trace_status"
fi
[[ -n "$before" && -n "$after" && -n "$traced" ]] || exit 1
