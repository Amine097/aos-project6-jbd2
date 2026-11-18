#!/usr/bin/env bash
# xfstests runner for CS-477 Part 2. Requires an externally built xfstests-dev.
# No devices are formatted here; xfstests itself MAY reformat/erase SCRATCH_DEV.
# Example:
# sudo scripts/run-xfstests.sh -x "$HOME/xfstests-dev" -g quick -k patched
# The xfstests-dev/local.config file must define TEST_DEV, TEST_DIR, SCRATCH_DEV,
# SCRATCH_MNT, and FSTYP=ext4. Use TWO disposable devices, never the OS disk.
set -euo pipefail
ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
# shellcheck source=scripts/part2-device-safe.sh
source "$ROOT/scripts/part2-device-safe.sh"
XFSTESTS_DIR=${XFSTESTS_DIR:-}
GROUP=quick
TEST_IDS=
KERNEL_LABEL=
EXCLUDE=
DRY=0
YES=0
usage() {
    cat <<USAGE
Usage: sudo $0 -x <xfstests-dev-dir> -k <vanilla|patched-tag> [-g quick|auto|...] [-e exclude-file] [-n] [-y] [-t "generic/455 generic/482"]
  -n  Dry-run / safety validation only. No test execution.
  -y  Explicitly authorize scratch erasure; unattended mode.
  -t  Explicit test IDs instead of the -g group, space-separated.
  -e  xfstests -E exclusion list (test IDs only). Reasons MUST be documented
      in a neighboring <exclude-file>.reasons file; both are copied to results.
Requirements: xfstests-dev/local.config with FSTYP=ext4, TEST_DEV, TEST_DIR,
              SCRATCH_DEV and SCRATCH_MNT; TEST and SCRATCH are separate.
WARNING: xfstests can ERASE/REFORMAT the SCRATCH device and tests can fail!
USAGE
}
while getopts ':x:g:k:e:t:nyh' opt; do
    case "$opt" in
        x) XFSTESTS_DIR=$OPTARG ;;
        g) GROUP=$OPTARG ;;
        k) KERNEL_LABEL=$OPTARG ;;
        e) EXCLUDE=$OPTARG ;;
        t) TEST_IDS=$OPTARG ;;
        n) DRY=1 ;;
        y) YES=1 ;;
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
if [[ -n $TEST_IDS ]]; then
    read -r -a args <<< "$TEST_IDS"
    (( ${#args[@]} )) || { echo "Expected explicit test IDs" >&2; exit 2; }
    for id in "${args[@]}"; do
        [[ $id =~ ^[a-z][a-z0-9_-]*/[0-9]+$ && -x $XFSTESTS_DIR/tests/$id ]] || {
            echo "Unknown test ID: $id" >&2; exit 2;
        }
    done
else
    args=(-g "$GROUP")
fi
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
# This wrapper supports three explicit devices and one ext4 configuration.
if [[ -n ${SCRATCH_DEV_POOL:-}${TEST_LOGDEV:-}${TEST_RTDEV:-}${SCRATCH_LOGDEV:-}${SCRATCH_RTDEV:-}${RECREATE_TEST_DEV:-} ]]; then
    echo "Remove extra device settings and RECREATE_TEST_DEV from the ext4 configuration." >&2
    exit 1
fi
TEST_REAL=$(readlink -e -- "$TEST_DEV")
SCRATCH_REAL=$(readlink -e -- "$SCRATCH_DEV")
devices=("$TEST_REAL" "$SCRATCH_REAL")
if [[ -n ${LOGWRITES_DEV:-} ]]; then
    LOGWRITES_DEV=$(readlink -e -- "$LOGWRITES_DEV")
    devices+=("$LOGWRITES_DEV")
fi
declare -A seen=()
for device in "${devices[@]}"; do
    part2_check_device "$device"
    # A whole device and one of its partitions are also an overlap.
    topology=$(lsblk -rn -o MAJ:MIN "$device")
    while IFS= read -r mm; do
        [[ ! ${seen[$mm]+present} ]] || { echo "Overlapping test devices ($mm)" >&2; exit 1; }
        seen[$mm]=1
    done <<< "$topology"
done
part2_check_ext4 "$TEST_REAL"
[[ -d $TEST_DIR && -d $SCRATCH_MNT ]] || {
    echo "Create the two dedicated mount directories first." >&2; exit 1;
}
TEST_DIR=$(realpath -e -- "$TEST_DIR")
SCRATCH_MNT=$(realpath -e -- "$SCRATCH_MNT")
if [[ $TEST_DIR == "$SCRATCH_MNT" || $TEST_DIR == "$SCRATCH_MNT/"* || $SCRATCH_MNT == "$TEST_DIR/"* ]]; then
    echo "Mount directories must be distinct and non-overlapping." >&2
    exit 1
fi
for directory in "$TEST_DIR" "$SCRATCH_MNT"; do
    if mountpoint -q -- "$directory" || [[ -n $(find "$directory" -mindepth 1 -maxdepth 1 -print -quit) ]]; then
        echo "Mount directory is busy: $directory" >&2
        exit 1
    fi
done
if (( ! DRY )); then
    (( EUID == 0 )) || { echo "Please run with sudo" >&2; exit 1; }
    (( YES )) || { echo "Use -y to authorize the tests on the verified devices." >&2; exit 2; }
fi
OUT="$ROOT/results/correctness/xfstests/${KERNEL_LABEL}"
mkdir -p "$OUT"
STAMP=$(date -u +%Y%m%dT%H%M%S%NZ)
PREFIX="$OUT/${STAMP}_${GROUP//\//_}"
{
    echo "date=$(date -Is)"
    echo "kernel=$(uname -r)"
    echo "kernel_build=$(uname -v)"
    echo "label=$KERNEL_LABEL"
    echo "xfstests=$(git -C "$XFSTESTS_DIR" -c safe.directory="$XFSTESTS_DIR" rev-parse HEAD 2>/dev/null ||
        cat "$XFSTESTS_DIR/.aos-upstream-commit" 2>/dev/null || echo unknown)"
    echo "test=$TEST_REAL"
    echo "scratch=$SCRATCH_REAL"
    echo "logwrites=${LOGWRITES_DEV:-not_set}"
    echo "group=$GROUP"
    echo "tests=${TEST_IDS:-none}"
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
[[ -z $EXCLUDE ]] || args+=(-E "$EXCLUDE")
# Keep each run's check output, per-test diagnostics and skip reasons together.
if [[ -n ${LOGWRITES_DEV:-} ]]; then
    dmsetup targets > "${PREFIX}.dm-targets.txt" 2>&1 || true
fi
set +e
(
    set -e
    cd "$XFSTESTS_DIR"
    export HOST_OPTIONS="$XFSTESTS_DIR/local.config"
    export RESULT_BASE="${PREFIX}.details"
    export FSTYP TEST_DEV TEST_DIR SCRATCH_DEV SCRATCH_MNT
    [[ -z ${LOGWRITES_DEV:-} ]] || export LOGWRITES_DEV
    if command -v gnumd5sum >/dev/null; then
        override=$(mktemp -d)
        trap 'rm -rf -- "$override"' EXIT
        ln -s "$(command -v gnumd5sum)" "$override/md5sum"
        export PATH="$override:$PATH"
    fi
    ./check "${args[@]}"
) 2>&1 | tee "${PREFIX}.check.log"
status=${PIPESTATUS[0]}
set -e
log="${PREFIX}.check.log"
if grep -Eq '^Failures:|^Failed [1-9][0-9]* of ' "$log"; then
    outcome=FAIL
elif (( status != 0 )) || grep -q '^Interrupted!' "$log"; then
    outcome=INCOMPLETE
elif grep -q '^Not run:' "$log"; then
    outcome=SKIPPED
elif grep -q '^Ran:' "$log" && grep -Eq '^Passed all [1-9][0-9]* tests' "$log"; then
    outcome=PASS
else
    outcome=INCOMPLETE
fi
{
    echo "exit_code=$status"
    echo "outcome=$outcome"
} | tee "${PREFIX}.status.txt"
[[ $outcome == PASS || $outcome == SKIPPED ]]
