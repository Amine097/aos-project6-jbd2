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

FSYNC_SRC="fast-commit-atc-2024/benchmarks/fsync_bm/fsync_bm.c"
FSYNC_COPY="bench/fsync_bm.c"
if [[ -f "$FSYNC_COPY" ]] && [[ -d "$(dirname "$FSYNC_SRC")" ]]; then
    cp -f "$FSYNC_COPY" "$FSYNC_SRC"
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
