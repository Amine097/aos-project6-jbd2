# shellcheck shell=bash
# shellcheck disable=SC2034  # variables are used by the scripts that source this file
# Sourced by the other scripts. Every path is derived from the repo root, so the
# repo can live anywhere. Override LINUX_DIR / ATC_DIR in the environment if needed.
REPO=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)

LINUX_BASE=8cd9520d35a6c38db6567e97dd93b1f11f185dc6   # Linux 7.1, pinned by the course
LINUX_URL=${LINUX_URL:-https://github.com/torvalds/linux.git}
LINUX_DIR=${LINUX_DIR:-$REPO/linux}

ATC_URL=https://github.com/harshadjs/fast-commit-atc-2024.git
ATC_COMMIT=09ef494327bb1f2f8c4c72bfd68a4126ab053e76
ATC_DIR=${ATC_DIR:-$REPO/fast-commit-atc-2024}

die() { echo "error: $*" >&2; exit 1; }
