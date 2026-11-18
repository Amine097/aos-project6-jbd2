#!/usr/bin/env bash
# xfstests runner for CS-477 Part 2. Requires an externally built xfstests-dev.
# No devices are formatted here; xfstests itself MAY reformat/erase SCRATCH_DEV.
# Example:
# sudo scripts/run-xfstests.sh -x "$HOME/xfstests-dev" -g quick -k patched
# The xfstests-dev/local.config file must define TEST_DEV, TEST_DIR, SCRATCH_DEV,
# SCRATCH_MNT, and FSTYP=ext4. Use TWO disposable devices, never the OS disk.
set -euo pipefail
ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
XFSTESTS_DIR=${XFSTESTS_DIR:-}
GROUP=quick
KERNEL_LABEL=
EXCLUDE=
DRY=0
usage() {
    cat <<USAGE
Usage: sudo $0 -x <xfstests-dev-dir> -k <vanilla|patched-tag> [-g quick|auto|...] [-e exclude-file] [-n]
  -n  Dry-run / safety validation only. No test execution.
  -e  xfstests -E exclusion list (test IDs only). Reasons MUST be documented
      in a neighboring <exclude-file>.reasons file; both are copied to results.
Requirements: xfstests-dev/local.config with FSTYP=ext4, TEST_DEV, TEST_DIR,
              SCRATCH_DEV and SCRATCH_MNT; TEST and SCRATCH are separate.
WARNING: xfstests can ERASE/REFORMAT the SCRATCH device and tests can fail!
USAGE
}
while getopts ':x:g:k:e:nh' opt; do
    case "$opt" in
        x) XFSTESTS_DIR=$OPTARG ;;
        g) GROUP=$OPTARG ;;
        k) KERNEL_LABEL=$OPTARG ;;
        e) EXCLUDE=$OPTARG ;;
        n) DRY=1 ;;
        h) usage; exit 0 ;;
        *) usage >&2; exit 2 ;;
    esac
done
[[ -n "$XFSTESTS_DIR" && -n "$KERNEL_LABEL" ]] || { usage >&2; exit 2; }
[[ $KERNEL_LABEL =~ ^[a-zA-Z0-9_-]+$ && $GROUP =~ ^[a-zA-Z0-9_/-]+$ ]] || {
    echo "Invalid kernel label or group" >&2; exit 2;
}
XFSTESTS_DIR=$(realpath -e -- "$XFSTESTS_DIR")
[[ -x "$XFSTESTS_DIR/check" && -f "$XFSTESTS_DIR/local.config" ]] || {
    echo "Missing executable ./check or local.config under $XFSTESTS_DIR" >&2; exit 1;
}
if [[ -n $EXCLUDE ]]; then
    EXCLUDE=$(realpath -e -- "$EXCLUDE")
    [[ -f "$EXCLUDE.reasons" ]] || {
        echo "Add $EXCLUDE.reasons describing every excluded test and why." >&2; exit 1;
    }
fi
# local.config is a trusted shell file maintained by the testing operator.
# shellcheck disable=SC1090,SC1091
source "$XFSTESTS_DIR/local.config"
: "${TEST_DEV:?set TEST_DEV in local.config}"
: "${SCRATCH_DEV:?set SCRATCH_DEV in local.config}"
: "${TEST_DIR:?set TEST_DIR in local.config}"
: "${SCRATCH_MNT:?set SCRATCH_MNT in local.config}"
[[ ${FSTYP:-} == ext4 ]] || { echo "Requires FSTYP=ext4" >&2; exit 1; }
[[ -b "$TEST_DEV" && -b "$SCRATCH_DEV" ]] || {
    echo "TEST_DEV and SCRATCH_DEV must exist as block devices" >&2; exit 1;
}
TEST_REAL=$(readlink -f -- "$TEST_DEV")
SCRATCH_REAL=$(readlink -f -- "$SCRATCH_DEV")
[[ "$TEST_REAL" != "$SCRATCH_REAL" ]] || {
    echo "TEST_DEV and SCRATCH_DEV must be different." >&2; exit 1;
}
root_source=$(findmnt -n -o SOURCE /)
root_parent=$(lsblk -spno NAME "$root_source" 2>/dev/null | tail -1 || :)
[[ -n $root_parent ]] || { echo "Cannot determine system root disk; refusing" >&2; exit 1; }
for device in "$TEST_REAL" "$SCRATCH_REAL"; do
    parent=$(lsblk -spno NAME "$device" 2>/dev/null | tail -1 || :)
    [[ -n "$parent" && "$parent" != "$root_parent" ]] || {
        echo "REFUSING device $device: it may be on the OS disk ($root_parent)." >&2; exit 1;
    }
    # Refuse test devices with mounted descendants: never run against in-use FS.
    if lsblk -nrpo MOUNTPOINTS "$device" | grep -q '[^[:space:]]'; then
        echo "REFUSING mounted device $device. Unmount it first." >&2; exit 1;
    fi
done
[[ $(blkid -o value -s TYPE "$TEST_REAL" 2>/dev/null || :) == ext4 ]] || {
    echo "TEST_DEV must already be formatted ext4; initialize it separately." >&2; exit 1;
}
if (( ! DRY )); then
    (( EUID == 0 )) || { echo "Please run with sudo" >&2; exit 1; }
    echo "Both TEST and SCRATCH MUST be disposable; tests may change them." >&2
    echo "xfstests WILL be allowed to reformat/erase $SCRATCH_REAL." >&2
    echo "TEST_DEV=$TEST_REAL  SCRATCH_DEV=$SCRATCH_REAL  GROUP=$GROUP" >&2
    read -r -p "Type ERASE-SCRATCH to continue: " answer
    [[ $answer == ERASE-SCRATCH ]] || { echo "Cancelled" >&2; exit 1; }
fi
OUT="$ROOT/results/correctness/xfstests/${KERNEL_LABEL}"
mkdir -p "$OUT"
STAMP=$(date -u +%Y%m%dT%H%M%SZ)
PREFIX="$OUT/${STAMP}_${GROUP//\//_}"
{
    echo "date=$(date -Is)"
    echo "kernel=$(uname -r)"
    echo "label=$KERNEL_LABEL"
    echo "xfstests=$(git -C "$XFSTESTS_DIR" rev-parse HEAD 2>/dev/null || echo unknown)"
    echo "test=$TEST_REAL"
    echo "scratch=$SCRATCH_REAL"
    echo "group=$GROUP"
    echo "cpu=$(grep -m1 'model name' /proc/cpuinfo || :)"
    echo "exclusions=${EXCLUDE:-none}"
    echo "dry_run=$DRY"
} > "${PREFIX}.metadata.txt"
if [[ -n $EXCLUDE ]]; then
    cp -- "$EXCLUDE" "${PREFIX}.exclusions.txt"
    cp -- "$EXCLUDE.reasons" "${PREFIX}.exclusion-reasons.txt"
else
    printf 'No tests excluded manually. Record suite skips separately from exclusions.\n' > "${PREFIX}.exclusions.txt"
fi
if (( DRY )); then
    echo "Safety checks passed; dry-run only. Metadata: ${PREFIX}.metadata.txt"
    exit 0
fi
args=(-g "$GROUP")
[[ -z $EXCLUDE ]] || args+=(-E "$EXCLUDE")
# xfstests check sometimes exits 0 despite individual test failures. Preserve ALL
# output and review the suite's results/<filesystem>/*.full and summary manually.
marker=$(mktemp)
trap 'rm -f -- "$marker"' EXIT
set +e
(
    cd "$XFSTESTS_DIR"
    export FSTYP TEST_DEV TEST_DIR SCRATCH_DEV SCRATCH_MNT
    ./check "${args[@]}"
) 2>&1 | tee "${PREFIX}.check.log"
status=${PIPESTATUS[0]}
set -e
# Copy per-test evidence generated by THIS run into the team repository.
if [[ -d "$XFSTESTS_DIR/results" ]]; then
    while IFS= read -r -d '' f; do
        rel=${f#"$XFSTESTS_DIR/results/"}
        mkdir -p -- "${PREFIX}.details/$(dirname -- "$rel")"
        cp -- "$f" "${PREFIX}.details/$rel"
    done < <(find "$XFSTESTS_DIR/results" -type f -newer "$marker" \
        \( -name '*.full' -o -name '*.bad' -o -name '*.out' \) -print0)
fi
printf 'exit_code=%s\n' "$status" | tee "${PREFIX}.status.txt"
if [[ -d "$XFSTESTS_DIR/results" ]]; then
    echo "xfstests detailed logs remain in $XFSTESTS_DIR/results" >> "${PREFIX}.status.txt"
fi
if grep -Eq '(^|[[:space:]])(Failures:|Failed:|failures:)' "${PREFIX}.check.log"; then
    echo "WARNING: inspect reported test failures (even if exit_code=0)." | tee -a "${PREFIX}.status.txt"
fi
exit "$status"
