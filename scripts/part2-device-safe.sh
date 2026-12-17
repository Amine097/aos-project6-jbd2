#!/usr/bin/env bash
# Read-only safety checks for a disposable block device on a normal VM or vng.
part2_check_device() {
    local dev=$1 real target_mm tree target_stack root_mount root_mm root_fs
    local root_sys root_dev root_stack disk mm swap
    real=$(readlink -e -- "$dev") && [[ -b $real ]] || {
        echo "Not a block device: $dev" >&2; return 1;
    }
    if ! target_mm=$(lsblk -dnr -o MAJ:MIN "$real") ||
       ! tree=$(lsblk -rn -o MAJ:MIN,MOUNTPOINTS "$real") ||
       ! target_stack=$(lsblk -srn -o MAJ:MIN,MOUNTPOINTS "$real") ||
       [[ ! $target_mm =~ ^[0-9]+:[0-9]+$ || -z $tree || -z $target_stack ]]; then
        echo "Cannot identify block-device topology: $real" >&2
        return 1
    fi
    root_mount=$(findmnt -n -o MAJ:MIN,FSTYPE /) || return 1
    read -r root_mm root_fs <<< "$root_mount"
    if [[ ! $root_mm =~ ^[0-9]+:[0-9]+$ ]] ||
       awk -v root="$root_mm" '$1 == root {found=1} END {exit !found}' <<< "$tree"; then
        echo "REFUSING $real: contains the root filesystem or its identity is unclear" >&2
        return 1
    fi
    if [[ -e /sys/dev/block/$root_mm ]]; then
        root_sys=$(readlink -e -- "/sys/dev/block/$root_mm") || return 1
        root_dev=/dev/${root_sys##*/}
        if [[ ! -b $root_dev ]] ||
           ! root_stack=$(lsblk -srn -o MAJ:MIN,TYPE "$root_dev") || [[ -z $root_stack ]]; then
            echo "Cannot identify backing disks for the root filesystem ($root_mm)" >&2
            return 1
        fi
        while read -r disk _; do
            if awk -v disk="$disk" '$1 == disk {found=1} END {exit !found}' <<< "$target_stack"; then
                echo "REFUSING $real: shares backing storage with root ($disk)" >&2
                return 1
            fi
        done <<< "$root_stack"
    elif [[ $root_mm != 0:* || $root_fs != @(virtiofs|9p|tmpfs|ramfs) ]]; then
        echo "Cannot establish that root ($root_mm, $root_fs) has no block device" >&2
        return 1
    fi

    # Reject mounted devices (including bind mounts) and active block consumers,
    # even when a device-mapper holder has no mount point of its own.
    if awk 'NF > 1 {busy=1} END {exit !busy}' <<< "$tree"$'\n'"$target_stack"; then
        echo "REFUSING $real: device or descendant is mounted or used as swap" >&2
        return 1
    fi
    while read -r mm _; do
        if [[ ! -d /sys/dev/block/$mm/holders ]] ||
           compgen -G "/sys/dev/block/$mm/holders/*" >/dev/null; then
            echo "REFUSING $real: cannot verify exclusive block access ($mm)" >&2
            return 1
        fi
    done <<< "$tree"
    [[ -r /proc/swaps ]] || return 1
    while read -r swap _; do
        [[ -b $swap ]] || continue
        mm=$(lsblk -dnr -o MAJ:MIN "$swap") || return 1
        if awk -v swap="$mm" '$1 == swap {found=1} END {exit !found}' <<< "$tree"; then
            echo "REFUSING $real: active swap ($swap)" >&2
            return 1
        fi
    done < /proc/swaps
    return 0
}

part2_check_ext4() {
    local features
    [[ $(blkid -p -o value -s TYPE "$1") == ext4 ]] || {
        echo "Expected an existing ext4 filesystem: $1" >&2; return 1;
    }
    features=$(dumpe2fs -h "$1" 2>/dev/null | grep '^Filesystem features:') || return 1
    [[ " $features " != *' fast_commit '* ]] || {
        echo "Fast commit is enabled on $1" >&2; return 1;
    }
    printf '%s\n' "$features"
}
