#!/usr/bin/env bash
# Compare standard jbd2 tracepoint transaction counts with /proc/fs/jbd2/*/info.
# Works on vanilla or patched kernels; relies on scripts/jbd2-stats.bt.
# Uses an ext4 test disk; only the temporary workload directory is removed.
# Usage: sudo scripts/jbd2-crosscheck.sh -d /dev/sdb [-n 200] [-s 4096] [-f 1] [-o results/jbd2-crosscheck]
set -euo pipefail

ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
# shellcheck source=scripts/part2-device-safe.sh
source "$ROOT/scripts/part2-device-safe.sh"
DEV='' N=200 SIZE=4096 FREQ=1 OUT="$ROOT/results/correctness/jbd2-crosscheck_$(date -u +%Y%m%dT%H%M%SZ)"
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
DEV=$(readlink -e -- "$DEV")
part2_check_device "$DEV"
part2_check_ext4 "$DEV"

# Encode Linux dev_t as displayed by jbd2 tracepoints (major:minor).
majmin=$(lsblk -dn -o MAJ:MIN "$DEV" | tr -d '[:space:]')
IFS=: read -r major minor <<< "$majmin"
[[ $major =~ ^[0-9]+$ && $minor =~ ^[0-9]+$ ]] || { echo "Cannot derive major:minor" >&2; exit 1; }
encoded=$(( (major << 20) | minor ))
mkdir -p -- "$(dirname -- "$OUT")"
OUT=$(realpath -m -- "$OUT")
if compgen -G "${OUT}.*" >/dev/null; then
    echo "Results already exist for output prefix: $OUT" >&2
    exit 1
fi
tmp=$(mktemp -d)
MNT="$tmp/mount"
mkdir "$MNT"
mounted=0
workdir=
cleanup() {
    local status=$?
    if (( mounted )); then
        [[ -z $workdir ]] || rm -rf -- "$workdir" || status=1
        umount "$MNT" || exit 1
    fi
    rm -rf -- "$tmp" || status=1
    exit "$status"
}
trap cleanup EXIT
mount -t ext4 -o data=ordered "$DEV" "$MNT"
mounted=1
workdir=$(mktemp -d "$MNT/jbd2-crosscheck.XXXXXXXX")
sync -f "$MNT"

J="/proc/fs/jbd2/$(basename -- "$(readlink -f -- "$DEV")")-"
info_file=
for candidate in "${J}"*/info; do
    [[ -f "$candidate" ]] && { info_file=$candidate; break; }
done
[[ -n "$info_file" ]] || { echo "Cannot locate journal info for $DEV" >&2; exit 1; }
custom=0
cat "$ROOT/scripts/jbd2-stats.bt" "$ROOT/scripts/jbd2-latency.bt" > "$tmp/program.bt"
if [[ -r /sys/kernel/tracing/events/jbd2/jbd2_delta_commit/format ]]; then
    cat "$ROOT/scripts/jbd2-delta.bt" >> "$tmp/program.bt"
    custom=1
fi
cat >> "$tmp/program.bt" <<'BPF'

tracepoint:jbd2:jbd2_run_stats
/args->dev == $1/
{
    printf("run_stats tid=%u blocks=%u logged=%u\n",
           args->tid, args->blocks, args->blocks_logged);
}
BPF
{
    echo "kernel=$(uname -r)"
    echo "kernel_build=$(uname -v)"
    echo "device=$DEV"
    echo "dev_t=$encoded"
    echo "major_minor=$majmin"
    echo "custom_trace=$custom"
    echo "benchmark=fsync_bm N=$N size=$SIZE freq=$FREQ"
    echo "time=$(date -Is)"
} > "${OUT}.metadata.txt"

# Both snapshots are taken by the child, inside the attachment window.
cat > "$tmp/workload.sh" <<'WORK'
#!/usr/bin/env bash
set -euo pipefail
info=$1 prefix=$2 dir=$3
shift 3
cat "$info" > "${prefix}.before.info"
"$@" > "${prefix}.workload.txt" 2>&1
sync -f "$dir"
cat "$info" > "${prefix}.after.info"
echo complete
WORK
printf -v workload '%q ' bash "$tmp/workload.sh" "$info_file" "$OUT" "$workdir" \
    "$ROOT/bench/bin/fsync_bm" "$workdir" "$N" "$SIZE" "$FREQ"
trace_status=0
bpftrace -q -c "$workload" "$tmp/program.bt" "$encoded" > "${OUT}.trace.txt" 2>&1 || trace_status=$?
if (( trace_status != 0 )) || ! grep -Fxq complete "${OUT}.trace.txt" ||
   [[ ! -s "${OUT}.before.info" || ! -s "${OUT}.after.info" ]]; then
    printf 'comparison=INCOMPLETE\nbpftrace_exit=%d\n' "$trace_status" | tee "${OUT}.summary.txt"
    exit 1
fi

before=$(awk '/^[[:space:]]*[0-9]+ transactions / {print $1; exit}' "${OUT}.before.info")
after=$(awk '/^[[:space:]]*[0-9]+ transactions / {print $1; exit}' "${OUT}.after.info")
traced=$(awk '/^@transactions: [0-9]+$/ {print $2; exit}' "${OUT}.trace.txt")
# Ring buffers can deliver records out of order if kjournald2 migrates.
# Check the TID set for one consecutive sequence (including 32-bit wrap).
tid_count=$(awk '
    /^run_stats tid=[0-9]+ / {
        split($2, pair, "=")
        tid = pair[2] + 0
        if (seen[tid]++) duplicate=1
        n++
    }
    END {
        for (tid in seen) {
            prev = (tid + 4294967295) % 4294967296
            if (!(prev in seen)) starts++
        }
        if (!duplicate && n && starts == 1) print n
    }
' "${OUT}.trace.txt")
fsyncs=$(awk '/fsyncs issued/ {print $1; exit}' "${OUT}.workload.txt")
# i advances by two. An even frequency has half the period in file iterations.
period=$FREQ
if (( FREQ % 2 == 0 )); then period=$((FREQ / 2)); fi
expected_fsyncs=$((2 * ((N - 1) / (2 * period) + 1)))
comparison=FAIL
if [[ -n $before && -n $after && -n $traced && -n $tid_count ]] &&
   (( traced > 0 && after - before == traced && tid_count == traced )) &&
   [[ $fsyncs == "$expected_fsyncs" ]]; then
    comparison=PASS
fi
# /proc reports rounded cumulative averages, not the exact total per metric.
# For those fields we provide a rough comparison, not a pass/fail assertion.
: > "${OUT}.averages.txt"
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
    [[ -z $before || -z $after ]] || echo "proc_transaction_delta=$((after - before))"
    echo "contiguous_tids=${tid_count:-unavailable}"
    echo "fsyncs=${fsyncs:-unavailable}"
    echo "expected_fsyncs=$expected_fsyncs"
    echo "comparison=$comparison"
    echo "Scope: transaction counts with continuous TIDs on an isolated mount."
    echo "Handle and block sums inferred from rounded /proc averages are approximate."
    cat "${OUT}.averages.txt"
} | tee "${OUT}.summary.txt"
[[ $comparison == PASS ]]
