#!/usr/bin/env bash
# CrashMonkey standalone runner (Linux 7.1 compatibility is NOT established).
# Never assumes that CrashMonkey's old out-of-tree modules work on Linux 7.1.
# CrashMonkey's -f device supplies block queue flags; -d /dev/cow_ram0 is its
# internal COW test device. No /dev/sda, root disk, or implicit formatting.
# Usage: sudo scripts/run-crashmonkey.sh -c ~/crashmonkey -f /dev/sdb \
#           -w build/tests/seq1/<workload>.so -k patched
set -euo pipefail
ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
# shellcheck source=scripts/part2-device-safe.sh
source "$ROOT/scripts/part2-device-safe.sh"
CM_DIR=
FLAG_DEV=
WORKLOAD=
KERNEL_LABEL=
IMAGE_KB=102400
DRY=0
usage() {
    cat <<USAGE
Usage: sudo $0 -c <crashmonkey-checkout> -f <nonroot-block-device> -w <workload.so> -k <vanilla|patched-tag> [-e image-kib] [-n]
  -w workload is relative to CrashMonkey checkout (or an absolute path).
  -n verify arguments and print command without running.
  Requires a successful CrashMonkey build: <checkout>/build/c_harness.
  The original CrashMonkey project is documented on older kernels;
  compatibility with Linux 7.1 must be established before claiming success.
USAGE
}
while getopts ':c:f:w:k:e:nh' opt; do
    case "$opt" in
        c) CM_DIR=$OPTARG ;;
        f) FLAG_DEV=$OPTARG ;;
        w) WORKLOAD=$OPTARG ;;
        k) KERNEL_LABEL=$OPTARG ;;
        e) IMAGE_KB=$OPTARG ;;
        n) DRY=1 ;;
        h) usage; exit 0 ;;
        *) usage >&2; exit 2 ;;
    esac
done
[[ -n $CM_DIR && -n $FLAG_DEV && -n $WORKLOAD && -n $KERNEL_LABEL ]] || { usage >&2; exit 2; }
[[ $KERNEL_LABEL =~ ^[a-zA-Z0-9_-]+$ && $IMAGE_KB =~ ^[1-9][0-9]*$ ]] || { echo "Invalid label or size" >&2; exit 2; }
CM_DIR=$(realpath -e -- "$CM_DIR")
[[ -b "$FLAG_DEV" ]] || { echo "Not a block device: $FLAG_DEV" >&2; exit 1; }
[[ -x "$CM_DIR/build/c_harness" ]] || {
    echo "Missing $CM_DIR/build/c_harness. Build/port CrashMonkey first." >&2; exit 1;
}
if [[ $WORKLOAD = /* ]]; then
    SO=$(realpath -e -- "$WORKLOAD")
else
    SO=$(realpath -e -- "$CM_DIR/$WORKLOAD")
fi
[[ -f "$SO" && $SO == *.so ]] || { echo "Expected a compiled CrashMonkey .so" >&2; exit 1; }
part2_check_device "$FLAG_DEV"
if findmnt -rn -S "$FLAG_DEV" >/dev/null; then
    echo "Refusing mounted device. Unmount before testing." >&2; exit 1
fi
CMD=("$CM_DIR/build/c_harness" -f "$FLAG_DEV" -d /dev/cow_ram0 -t ext4 -e "$IMAGE_KB" -P -c -v "$SO")
if (( DRY )); then
    printf 'DRY RUN (not executed):'; printf ' %q' "${CMD[@]}"; printf '\n'
    exit 0
fi
(( EUID == 0 )) || { echo "Run with sudo" >&2; exit 1; }
for module in cow_brd disk_wrapper; do
    [[ -f "$CM_DIR/build/$module.ko" ]] || {
        echo "Module was not built for the running kernel: $module.ko" >&2
        exit 1
    }
    vermagic=$(modinfo -F vermagic "$CM_DIR/build/$module.ko")
    [[ ${vermagic%% *} == "$(uname -r)" ]] || {
        echo "Module vermagic does not match the running kernel: $module" >&2
        exit 1
    }
done
mkdir -p /mnt/snapshot
if [[ -e /dev/cow_ram0 || -d /sys/module/disk_wrapper ]] ||
   mountpoint -q /mnt/snapshot || [[ -n $(find /mnt/snapshot -mindepth 1 -maxdepth 1 -print -quit) ]]; then
    echo "CrashMonkey devices or snapshot directory already in use" >&2
    exit 1
fi
OUT="$ROOT/results/correctness/crashmonkey/$KERNEL_LABEL"
mkdir -p -- "$OUT"
STAMP=$(date -u +%Y%m%dT%H%M%S%NZ)
BASE="$OUT/${STAMP}_$(basename "$SO" .so)"
{
    echo "date=$(date -Is)"
    echo "kernel=$(uname -r)"
    echo "kernel_build=$(uname -v)"
    echo "label=$KERNEL_LABEL"
    echo "crashmonkey_commit=$(git -C "$CM_DIR" rev-parse HEAD 2>/dev/null || echo unknown)"
    echo "workload=$SO"
    echo "flag_device=$FLAG_DEV"
    echo "image_kib=$IMAGE_KB"
    echo "mode=ordered_replay_and_auto_check"
} > "${BASE}.metadata.txt"
marker=$(mktemp)
trap 'rm -f -- "$marker"' EXIT
set +e
(
    cd "$CM_DIR/build"
    "${CMD[@]}"
) 2>&1 | tee "${BASE}.stdout.log"
status=${PIPESTATUS[0]}
set -e
# Preserve newly written CrashMonkey per-workload logs in our project results.
mkdir -p "${BASE}.details"
while IFS= read -r -d '' f; do
    rel=${f#"$CM_DIR/build/"}
    mkdir -p "${BASE}.details/$(dirname -- "$rel")"
    cp -- "$f" "${BASE}.details/$rel"
done < <(find "$CM_DIR/build" -type f -newer "$marker" \
    \( -name '*.log' -o -path '*/diff_results/*' \) -print0)
{
    echo "exit_code=$status"
    echo "Check stdout and CrashMonkey's per-workload logs for crash-consistency failures."
    echo "An exit status of zero alone is NOT proof that all crash states passed."
} | tee "${BASE}.status.txt"
exit "$status"
