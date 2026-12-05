#!/usr/bin/env bash
# Explicitly destructive: repartition one existing DISPOSABLE disk into
# TEST/SCRATCH/LOGWRITES; NEVER use the root disk. No extra VMware disk.
# Usage: sudo scripts/part2-prepare-disk.sh --erase-test-disk /dev/sdb
set -euo pipefail
ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
# shellcheck source=scripts/part2-device-safe.sh
source "$ROOT/scripts/part2-device-safe.sh"
[[ $# == 2 && $1 == --erase-test-disk ]] || {
    echo "Usage: sudo $0 --erase-test-disk /dev/sdb" >&2
    echo "WARNING: PERMANENTLY ERASING THE ENTIRE TARGET DISK" >&2
    exit 2
}
DISK=$(readlink -f -- "$2")
[[ ${EUID} == 0 ]] || { echo 'Run as root.' >&2; exit 1; }
[[ -b "$DISK" && $(lsblk -dn -o TYPE "$DISK") == disk ]] || {
    echo "Must provide a whole block disk, not a partition: $DISK" >&2; exit 1;
}
part2_check_device "$DISK"
bytes=$(blockdev --getsize64 "$DISK")
if (( bytes >= 16*1024**3 )); then
    test_gib=4; scratch_gib=4
elif (( bytes >= 5*1024**3 )); then
    test_gib=1; scratch_gib=1
else
    echo "Disk too small for 3 partitions. Increase only test image if using vng." >&2
    exit 1
fi
command -v sgdisk >/dev/null || { echo 'Install gdisk' >&2; exit 1; }
for tool in wipefs partprobe mkfs.ext4 udevadm; do
    command -v "$tool" >/dev/null || { echo "Missing command: $tool" >&2; exit 1; }
done
if [[ $DISK == *[0-9] ]]; then suffix=p; else suffix=; fi
T="${DISK}${suffix}1"; S="${DISK}${suffix}2"; L="${DISK}${suffix}3"
printf 'DESTRUCTIVE: erasing %s (%s bytes), making %s %s %s\n' "$DISK" "$bytes" "$T" "$S" "$L" >&2
# The dangerous operation is gated by the explicit --erase-test-disk flag.
wipefs -a "$DISK"
sgdisk --zap-all "$DISK" >/dev/null
sgdisk -n "1:2048:+${test_gib}G" -t 1:8300 -c 1:AOS_TEST "$DISK" >/dev/null
sgdisk -n "2:0:+${scratch_gib}G" -t 2:8300 -c 2:AOS_SCRATCH "$DISK" >/dev/null
sgdisk -n '3:0:0' -t 3:8300 -c 3:AOS_LOGWRITES "$DISK" >/dev/null
partprobe "$DISK"
udevadm settle
for dev in "$T" "$S" "$L"; do [[ -b "$dev" ]] || { echo "Missing $dev after repartition" >&2; exit 1; }; done
# Only TEST is formatted here. xfstests formats SCRATCH itself.
mkfs.ext4 -F -q -L AOS_TEST "$T"
mkdir -p "$ROOT/config"
mkdir -p /mnt/aos-xfstest /mnt/aos-scratch
printf 'FSTYP=ext4\nTEST_DEV=%q\nTEST_DIR=/mnt/aos-xfstest\nSCRATCH_DEV=%q\nSCRATCH_MNT=/mnt/aos-scratch\nLOGWRITES_DEV=%q\n' "$T" "$S" "$L" > "$ROOT/config/xfstests.local.config"
chmod 0644 "$ROOT/config/xfstests.local.config"
printf 'Created config/xfstests.local.config. TEST=%s SCRATCH=%s LOGWRITES=%s\n' "$T" "$S" "$L"
