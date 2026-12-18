#!/bin/bash
# Create the benchmark filesystem: ext4 WITHOUT fast_commit. DESTROYS the target.
#
# Usage: scripts/mkdisk.sh <target> [size]
#   <target> an image file for vng (e.g. disks/test.img; size default 4G), or
#            a block device in a VM: a dedicated extra virtual disk, NEVER the root
#            disk (needs root; asks for confirmation unless AOS_YES=1).
# Lazy init is disabled so no background itable/journal zeroing perturbs the runs.
set -euo pipefail
source "$(dirname "$0")/common.sh"
[ $# -ge 1 ] || die "usage: $0 <image-file|block-device> [size]"
T=$1; SIZE=${2:-4G}
PATH=$PATH:/usr/sbin:/sbin   # mkfs/dumpe2fs for non-root users
MKFS_OPTS=(-F -q -O ^fast_commit -E "lazy_itable_init=0,lazy_journal_init=0")

if [ -b "$T" ]; then
    if grep -q . < <(lsblk -nro MOUNTPOINTS "$T" 2>/dev/null) || grep -q "^$(readlink -f "$T")[0-9p]* " /proc/mounts; then
        die "$T (or one of its partitions) is mounted: refusing"
    fi
    lsblk "$T"
    if [ "${AOS_YES:-0}" != 1 ]; then
        read -r -p "Erase $T and create a new ext4 on it? Type 'yes': " ans
        [ "$ans" = yes ] || die "aborted"
    fi
    mkfs.ext4 "${MKFS_OPTS[@]}" "$T"
else
    if [ -e "$T" ] && [[ "$T" != *.img ]]; then
        die "$T exists and is not a .img file: refusing to overwrite"
    fi
    mkdir -p "$(dirname "$T")"
    rm -f "$T"
    truncate -s "$SIZE" "$T"
    mkfs.ext4 "${MKFS_OPTS[@]}" "$T"
fi
echo "created ext4 on $T: $(dumpe2fs -h "$T" 2>/dev/null | grep -i '^Filesystem features')"
