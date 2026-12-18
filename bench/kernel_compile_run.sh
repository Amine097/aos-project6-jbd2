#!/bin/bash

if [ "$#" -lt 1 ] || [ -z "${1:-}" ]; then
    echo "Usage: $0 <tarball_path>" >&2
    exit 1
fi

EXPECTED_KERNEL_DIR="linux-5.15.144"
RAW_TARBALL="$1"
case "$RAW_TARBALL" in
    /*) TARBALL="$RAW_TARBALL" ;;
    *)  TARBALL="$PWD/$RAW_TARBALL" ;;
esac
if [ ! -f "$TARBALL" ]; then
    echo "Error: kernel tarball '$TARBALL' not found. Download it on the host and pass its path as \$2 or KERNEL_TARBALL." >&2
    exit 1
fi

mkdir -p /tmp/mnt
mount /dev/vda /tmp/mnt
cd /tmp/mnt || exit 1
time tar -xf "$TARBALL"
cd "$EXPECTED_KERNEL_DIR" || exit 1
time make olddefconfig
time make -j"$(nproc)"
