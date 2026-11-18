#!/bin/bash
# CI checks (GitHub Actions runs them on every push); also runnable locally.
#
#   scripts/ci.sh scripts           bash -n + shellcheck on scripts/ and bench/
#   scripts/ci.sh kernel <on|off>   fetch Linux at the base commit, git am patches/,
#                                   checkpatch (on only), then build fs/jbd2/ and fs/ext4/
#                                   with CONFIG_WERROR and CONFIG_JBD2_DELTA_STATS on/off
#
# The kernel check uses its own tree, CI_LINUX_DIR (default <repo>/ci-linux, git-ignored):
# it recreates branch "aos" and the .config there, so never point it at your work tree.
set -euo pipefail
# shellcheck source=scripts/common.sh
source "$(dirname "$0")/common.sh"
CI_LINUX_DIR=${CI_LINUX_DIR:-$REPO/ci-linux}

check_scripts() {
    local files=("$REPO"/scripts/*.sh "$REPO"/bench/*.sh) f
    for f in "${files[@]}"; do bash -n "$f"; done
    shellcheck -x -S warning "${files[@]}"
    echo "scripts: OK (${#files[@]} files)"
}

check_kernel() {
    local mode=$1 patches has_opt patch
    [ "$mode" = on ] || [ "$mode" = off ] || die "usage: $0 kernel <on|off>"
    [ "$CI_LINUX_DIR" != "$LINUX_DIR" ] || die "CI_LINUX_DIR must not be your work tree ($LINUX_DIR)"

    # git am needs a committer identity; CI runners have none.
    if ! git config user.email >/dev/null; then
        export GIT_COMMITTER_NAME=ci GIT_COMMITTER_EMAIL=ci@localhost
    fi
    "$REPO/scripts/get-linux.sh" -f "$CI_LINUX_DIR"

    shopt -s nullglob
    patches=("$REPO"/patches/*.patch)
    if [ "$mode" = on ] && [ ${#patches[@]} -gt 0 ]; then
        # Ignored: MAINTAINERS reminder for new files, and the trace-event
        # style "__field( type, name )" / split format strings that
        # include/trace/events/*.h use everywhere.
        for patch in "${patches[@]}"; do
            # A tracked path can be auto-detected as a source file.
            "$CI_LINUX_DIR/scripts/checkpatch.pl" --no-tree -q \
                --ignore FILE_PATH_CHANGES,SPLIT_STRING,SPACING - < "$patch" ||
                die "checkpatch failed for $patch"
        done
        echo "checkpatch: OK"
    fi

    cd "$CI_LINUX_DIR"
    rm -f .config
    make -s defconfig
    scripts/kconfig/merge_config.sh -m -Q .config "$REPO/scripts/aos.config" >/dev/null
    scripts/config --enable WERROR
    has_opt=0
    grep -q '^config JBD2_DELTA_STATS' fs/jbd2/Kconfig && has_opt=1
    if [ $has_opt = 1 ]; then
        if [ "$mode" = on ]; then scripts/config --enable JBD2_DELTA_STATS
        else scripts/config --disable JBD2_DELTA_STATS; fi
    else
        echo "note: patches/ do not add CONFIG_JBD2_DELTA_STATS, building plain jbd2/ext4"
    fi
    make -s olddefconfig
    if [ $has_opt = 1 ]; then
        if [ "$mode" = on ]; then grep -qx 'CONFIG_JBD2_DELTA_STATS=y' .config
        else grep -qx '# CONFIG_JBD2_DELTA_STATS is not set' .config; fi ||
            die "CONFIG_JBD2_DELTA_STATS is not $mode after olddefconfig"
    fi

    make -j"$(nproc)" fs/jbd2/ fs/ext4/

    if [ $has_opt = 1 ]; then
        local n
        n=$(nm fs/jbd2/built-in.a 2>/dev/null | grep -c ' T jbd2_delta_' || true)
        if [ "$mode" = on ] && [ "$n" -eq 0 ]; then die "delta code not linked with the option on"; fi
        if [ "$mode" = off ] && [ "$n" -ne 0 ]; then die "delta code linked with the option off"; fi
    fi
    echo "kernel ($mode): OK, ${#patches[@]} patch(es)"
}

case "${1:-}" in
    scripts) check_scripts ;;
    kernel) check_kernel "${2:-}" ;;
    *) die "usage: $0 scripts | kernel <on|off>" ;;
esac
