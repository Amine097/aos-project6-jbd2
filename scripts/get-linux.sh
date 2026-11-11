#!/bin/bash
# Fetch Linux at the course base commit and apply patches/*.patch with git am,
# on a branch named "aos".
#
# Usage: scripts/get-linux.sh [-f] [linux_dir]      (default linux_dir: <repo>/linux)
#   -f  recreate branch "aos" if it already exists. Commits on it that you did not
#       export with scripts/export-patches.sh are only reachable via git reflog.
#
# Works on an empty directory (shallow fetch, ~250 MB) or an existing checkout.
set -euo pipefail
source "$(dirname "$0")/common.sh"

FORCE=0
if [ "${1:-}" = -f ]; then FORCE=1; shift; fi
DIR=${1:-$LINUX_DIR}
BRANCH=aos

if [ ! -d "$DIR/.git" ]; then
    mkdir -p "$DIR"
    git -C "$DIR" init -q
    git -C "$DIR" remote add origin "$LINUX_URL"
fi

if ! git -C "$DIR" cat-file -e "$LINUX_BASE^{commit}" 2>/dev/null; then
    echo "Fetching Linux $LINUX_BASE (shallow)..."
    git -C "$DIR" fetch --depth 1 origin "$LINUX_BASE" ||
        git -C "$DIR" fetch --depth 1 origin tag v7.1
    git -C "$DIR" cat-file -e "$LINUX_BASE^{commit}" 2>/dev/null ||
        die "base commit $LINUX_BASE not found after fetch"
fi

[ -d "$DIR/.git/rebase-apply" ] && die "a git am/rebase is in progress in $DIR; finish or abort it first"
[ -z "$(git -C "$DIR" status --porcelain --untracked-files=no)" ] ||
    die "$DIR has uncommitted changes; commit or stash them first"

if git -C "$DIR" rev-parse -q --verify "refs/heads/$BRANCH" >/dev/null && [ $FORCE = 0 ]; then
    die "branch '$BRANCH' already exists in $DIR (use -f to recreate it from base + patches/)"
fi

git -C "$DIR" checkout -q -B "$BRANCH" "$LINUX_BASE"

shopt -s nullglob
PATCHES=("$REPO"/patches/*.patch)
if [ ${#PATCHES[@]} -gt 0 ]; then
    git -C "$DIR" am -q -3 "${PATCHES[@]}"
fi
echo "$DIR: branch '$BRANCH' = base + ${#PATCHES[@]} patch(es)"
git -C "$DIR" log --oneline "$LINUX_BASE~0" -1 | sed 's/^/  base: /'
git -C "$DIR" log --oneline "$LINUX_BASE..HEAD" | sed 's/^/  /'
