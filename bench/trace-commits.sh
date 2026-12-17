#!/bin/bash
# Record one line per jbd2 commit of a device while a command runs, from the
# jbd2_delta_commit tracepoint (patched kernel) through tracefs: no bpftrace needed.
# Optionally also count the bytes that a program asks to write (write/pwrite64 syscalls).
# Run as root, in the vng guest or in a VM.
#
# Usage: bench/trace-commits.sh -d <dev> -o <commits.log> [-w <comm>] -- <command...>
#   -d  block device of the test fs (its jbd2 commits only)
#   -o  output: one line "tid=<tid> logged=<bytes> needed=<bytes>" per commit, the format read by
#       report/presentation/summarise.py and scripts/commit-stats.py, then a "# totals" footer
#   -w  also sum the write()/pwrite64() byte counts of processes named <comm> (e.g. filebench),
#       or of every process with -w '*'
#
# logged = (metadata + descriptor + revoke + commit blocks) * block size
# needed = changed bytes of known blocks + non-zero bytes of new blocks + revoke record bytes
set -euo pipefail
die() { echo "error: $*" >&2; exit 1; }
usage() { sed -n '7,11p' "$0" >&2; exit 2; }

DEV='' OUT='' COMM=''
while getopts 'd:o:w:h' o; do
    case $o in d) DEV=$OPTARG ;; o) OUT=$OPTARG ;; w) COMM=$OPTARG ;; *) usage ;; esac
done
shift $((OPTIND - 1))
[[ -n $DEV && -n $OUT && $# -gt 0 ]] || usage
[[ $(id -u) == 0 ]] || die "must run as root"

TRACEFS=/sys/kernel/tracing
mountpoint -q "$TRACEFS" || mount -t tracefs nodev "$TRACEFS"
[[ -d $TRACEFS/events/jbd2/jbd2_delta_commit ]] ||
    die "jbd2_delta_commit missing: boot the patched kernel (CONFIG_JBD2_DELTA_STATS=y)"
RDEV=$(readlink -e -- "$DEV") || die "no such device: $DEV"
[[ -b $RDEV ]] || die "$RDEV is not a block device"
IFS=: read -r major minor < <(lsblk -dnr -o MAJ:MIN "$RDEV")
encoded=$(( (major << 20) | minor ))

T=$TRACEFS/instances/aos-commits-$$
raw=$(mktemp) wraw=$(mktemp)
readers=()
# shellcheck disable=SC2329  # called by the EXIT trap
cleanup() {
    local status=$?
    [[ -d $T ]] && echo 0 > "$T/tracing_on"
    for p in "${readers[@]}"; do kill "$p" 2>/dev/null || :; done
    wait 2>/dev/null || :
    [[ -d $T ]] && rmdir "$T"
    [[ -d $T-w ]] && rmdir "$T-w"
    rm -f -- "$raw" "$wraw"
    exit "$status"
}
trap cleanup EXIT

mkdir "$T"
echo 0 > "$T/tracing_on"
echo 8192 > "$T/buffer_size_kb"
echo "dev == $encoded" > "$T/events/jbd2/jbd2_delta_commit/filter"
echo 1 > "$T/events/jbd2/jbd2_delta_commit/enable"
cat "$T/trace_pipe" > "$raw" & readers+=($!)
if [[ -n $COMM ]]; then
    mkdir "$T-w"
    echo 0 > "$T-w/tracing_on"
    echo 16384 > "$T-w/buffer_size_kb"
    for e in sys_enter_write sys_enter_pwrite64; do
        [[ $COMM == '*' ]] || echo "comm == \"$COMM\"" > "$T-w/events/syscalls/$e/filter"
        echo 1 > "$T-w/events/syscalls/$e/enable"
    done
    cat "$T-w/trace_pipe" > "$wraw" & readers+=($!)
    echo 1 > "$T-w/tracing_on"
fi
echo 1 > "$T/tracing_on"

status=0
"$@" || status=$?

sync
sleep 1
echo 0 > "$T/tracing_on"
[[ -z $COMM ]] || echo 0 > "$T-w/tracing_on"
sleep 1
for f in "$T" "$T-w"; do
    [[ -d $f ]] || continue
    for s in "$f"/per_cpu/cpu*/stats; do
        o=$(awk '/^overrun:/ {print $2}' "$s"); (( o == 0 )) || die "trace buffer overrun in $f ($o events lost)"
    done
done

mkdir -p "$(dirname "$OUT")"
{
    awk '{
        for (i = 1; i < NF; i++) v[$i] = $(i + 1)
        if (!("tid" in v)) next
        logged = (v["meta"] + v["desc"] + v["revoke_blocks"] + v["commit"]) * v["bs"]
        needed = v["changed"] + v["new_nonzero"] + v["revoke_bytes"]
        printf "tid=%s logged=%d needed=%d\n", v["tid"], logged, needed
        delete v
    }' "$raw"
    echo "# totals: command=\"$*\" exit=$status dev=$RDEV ($major:$minor)"
    if [[ -n $COMM ]]; then
        gawk -v comm="$COMM" '
            match($0, /count: (0x)?[0-9a-f]+/) { n++; c = substr($0, RSTART + 7, RLENGTH - 7); b += strtonum(c ~ /^0x/ ? c : "0x" c) }
            END { printf "# writes: comm=%s write_calls=%d write_bytes=%d\n", comm, n, b }' "$wraw"
    fi
} > "$OUT"
echo "$(grep -c '^tid=' "$OUT") commits -> $OUT"
exit "$status"
