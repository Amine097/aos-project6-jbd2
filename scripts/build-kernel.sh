#!/bin/bash
# Configure (first time only) and build the kernel.
#
# Usage: scripts/build-kernel.sh [linux_dir]        (default linux_dir: <repo>/linux)
#
# - No .config yet: "vng --kconfig" if virtme-ng is installed, else "make defconfig".
#   Lab 1 VM users: create .config with the Lab 1 steps first (x86_64_defconfig +
#   course kernel.config); this script keeps it and only adds our options.
# - Always merges scripts/aos.config, then runs olddefconfig and make -j$(nproc).
#   Re-merging an unchanged config does not trigger a full rebuild.
set -euo pipefail
source "$(dirname "$0")/common.sh"
DIR=${1:-$LINUX_DIR}
[ -f "$DIR/Makefile" ] || die "$DIR is not a Linux tree (run scripts/get-linux.sh first)"
cd "$DIR"

if [ ! -f .config ]; then
    if command -v vng >/dev/null; then
        echo "No .config: generating a virtme-ng config (vng --kconfig)"
        vng --kconfig
    else
        echo "No .config: using make defconfig"
        make defconfig
    fi
fi

scripts/kconfig/merge_config.sh -m -Q .config "$REPO/scripts/aos.config" >/dev/null
make olddefconfig >/dev/null
for opt in $(grep -oE '^CONFIG_[A-Z0-9_]+=y' "$REPO/scripts/aos.config"); do
    grep -qx "$opt" .config || echo "warning: $opt was dropped by olddefconfig (missing dependency?)" >&2
done

make -j"$(nproc)"
echo "Built $(make -s kernelrelease) at $DIR/$(make -s image_name)"
