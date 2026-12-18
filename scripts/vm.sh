#!/bin/bash
# Option A (WSL2 / Linux host with KVM): boot the kernel built in linux/ in a
# throwaway QEMU/KVM guest with virtme-ng (~8 s). A kernel crash only kills the guest.
#
#   scripts/vm.sh                interactive root shell in the guest (exit to leave)
#   scripts/vm.sh 'cmd ...'      run a command in the guest, then return
#
# The guest sees the host filesystem read-only, in the same current directory, so
# repo-relative paths work. results/ is writable. The test disk is the guest's /dev/vda.
# Env: LINUX_DIR (default <repo>/linux), DISK (default <repo>/disks/test.img),
#      VM_MEM (default 2G), VM_CPUS (default: all host CPUs).
set -euo pipefail
source "$(dirname "$0")/common.sh"
DISK=${DISK:-$REPO/disks/test.img}
[ -f "$DISK" ] || die "test disk $DISK missing (create it with scripts/mkdisk.sh $DISK)"
mkdir -p "$REPO/results"

CMD=(vng -r "$LINUX_DIR" --user root --memory "${VM_MEM:-2G}" --disk "$DISK" --rwdir "$REPO/results")
[ -n "${VM_CPUS:-}" ] && CMD+=(--cpus "$VM_CPUS")
[ $# -gt 0 ] && CMD+=(-- "$*")
# Right after "usermod -aG kvm" the current session lacks the group: go through sg.
if [ -w /dev/kvm ] || grep -qw kvm <<< "$(id -nG)"; then
    "${CMD[@]}"
else
    sg kvm -c "$(printf '%q ' "${CMD[@]}")"
fi
