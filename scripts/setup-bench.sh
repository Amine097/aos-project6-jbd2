#!/bin/bash
# Fetch the ATC'24 Fast Commit artifact at a pinned commit and build fsync_bm
# into bench/bin/ (git-ignored).
#
# Usage: scripts/setup-bench.sh                     (artifact goes to <repo>/fast-commit-atc-2024)
#
# Only the artifact's benchmark *sources* and workload files are used. Its prebuilt
# bin/ and kernel-images/ are untrusted binaries: do not run them.
set -euo pipefail
source "$(dirname "$0")/common.sh"

if [ ! -d "$ATC_DIR/.git" ]; then
    git clone -q "$ATC_URL" "$ATC_DIR"
fi
if [ "$(git -C "$ATC_DIR" rev-parse HEAD)" != "$ATC_COMMIT" ]; then
    git -C "$ATC_DIR" cat-file -e "$ATC_COMMIT^{commit}" 2>/dev/null || git -C "$ATC_DIR" fetch -q origin
    git -C "$ATC_DIR" checkout -q "$ATC_COMMIT"
fi
echo "artifact: $ATC_DIR @ $(git -C "$ATC_DIR" rev-parse --short HEAD)"

FSYNC_SRC="$ATC_DIR/benchmarks/fsync_bm/fsync_bm.c"
FSYNC_COPY="$REPO/bench/fsync_bm.c"
if [[ -f "$FSYNC_COPY" ]] && [[ -d "$(dirname "$FSYNC_SRC")" ]]; then
    cp -f "$FSYNC_COPY" "$FSYNC_SRC"
fi
echo "replaced fsync benchmark"

KCOMPILE_SRC="$ATC_DIR/workloads/kernel-compile/run.sh"
KCOMPILE_COPY="$REPO/bench/kernel_compile_run.sh"
if [[ -f "$KCOMPILE_COPY" ]] && [[ -f "$KCOMPILE_SRC" ]]; then
    cp -f "$KCOMPILE_COPY" "$KCOMPILE_SRC"
    chmod +x "$KCOMPILE_SRC"
fi
echo "replaced kernel-compile run script"

TARBALL="$REPO/disks/linux-5.15.144.tar.xz"
mkdir -p "$(dirname "$TARBALL")"
if [ ! -f "$TARBALL" ]; then
    echo "downloading linux-5.15.144.tar.xz..."
    wget -q -O "$TARBALL" "https://cdn.kernel.org/pub/linux/kernel/v5.x/linux-5.15.144.tar.xz"
    echo "download complete"
fi

mkdir -p "$REPO/bench/bin"
SRC=$ATC_DIR/benchmarks/fsync_bm/fsync_bm.c
OUT=$REPO/bench/bin/fsync_bm
# The source calls open(O_CREAT) without a mode, which _FORTIFY_SOURCE rejects.
# Static so the same binary runs in the vng guest and in any VM.
CFLAGS=(-O2 -U_FORTIFY_SOURCE)
if ! gcc "${CFLAGS[@]}" -static -o "$OUT" "$SRC" 2>/dev/null; then
    echo "static link failed (libc6-dev missing libc.a?), building a dynamic binary" >&2
    gcc "${CFLAGS[@]}" -o "$OUT" "$SRC"
fi
echo "built $OUT"
