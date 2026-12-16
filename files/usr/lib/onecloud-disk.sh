# SPDX-License-Identifier: GPL-2.0-only
# Shared by the OneCloud disk tools. Refuse ambiguous or unexpected layouts.
die() { echo "ERROR: $*" >&2; exit 1; }

detect_root() {
    [ "$(id -u)" = 0 ] || die "Run as root."
    [ "$(cat /tmp/sysinfo/board_name)" = thunder,onecloud ] || die "Unsupported board."
    local dev path
    dev=$(awk '$5 == "/" && / - ext4 / {print $3}' /proc/self/mountinfo)
    [ -n "$dev" ] || die "Expected an ext4 root."
    path=$(readlink -f "/sys/dev/block/$dev") || die "Unknown root device."
    ROOT_NAME=${path##*/}
    case "$ROOT_NAME" in
        mmcblk[01]p2) DISK_NAME=${ROOT_NAME%p2}; BOOT_NAME=${DISK_NAME}p1 ;;
        sd[a-z]2) DISK_NAME=${ROOT_NAME%2}; BOOT_NAME=${DISK_NAME}1 ;;
        *) die "Unexpected root partition: $ROOT_NAME" ;;
    esac
    ROOT_DEV=/dev/$ROOT_NAME
    [[ -b $ROOT_DEV && -b /dev/$BOOT_NAME ]] || die "Missing boot or root device."
    [ "$(cat "/sys/class/block/$ROOT_NAME/dev")" = "$dev" ] || die "Root device mismatch."
}

# Do not rely on consecutive partition numbers.
check_layout() {
    local entry
    for entry in "/sys/class/block/$1"/*/partition; do
        [ -f "$entry" ] || continue
        case "$(cat "$entry")" in 1|2) ;; *) die "Extra partition: $entry" ;; esac
    done
}
