#!/bin/bash
# Regenerate patches/ from the commits <base>..HEAD of the Linux checkout.
# Old patches/*.patch files are removed first, so patches/ always mirrors the branch.
#
# Usage: scripts/export-patches.sh [linux_dir]      (default linux_dir: <repo>/linux)
set -euo pipefail
source "$(dirname "$0")/common.sh"
DIR=${1:-$LINUX_DIR}

git -C "$DIR" merge-base --is-ancestor "$LINUX_BASE" HEAD 2>/dev/null ||
    die "HEAD of $DIR is not based on $LINUX_BASE"
if [ -n "$(git -C "$DIR" status --porcelain --untracked-files=no)" ]; then
    echo "warning: uncommitted changes in $DIR are NOT exported" >&2
fi

mkdir -p "$REPO/patches"
rm -f "$REPO"/patches/*.patch
N=$(git -C "$DIR" rev-list --count "$LINUX_BASE..HEAD")
if [ "$N" -eq 0 ]; then
    echo "No commits on top of the base: patches/ is now empty."
    exit 0
fi
# --zero-commit / --no-signature: identical commits give byte-identical patch
# files, so re-exporting does not create noise in the team repo.
git -C "$DIR" format-patch -q --zero-commit --no-signature -o "$REPO/patches" "$LINUX_BASE..HEAD"
echo "Exported $N patch(es) to patches/:"
for p in "$REPO"/patches/*.patch; do echo "  ${p##*/}"; done
