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

# Shared by installation and sysupgrade. Mount policy depends on the caller.
check_emmc() {
    local sys=/sys/class/block/mmcblk1 expected_cid="$1" sectors="$2"
    if [ ! -b /dev/mmcblk1 ] || [ "$(cat "$sys/device/type")" != MMC ] ||
       [ "$(cat "$sys/removable")" != 0 ] || [ "$(cat "$sys/ro")" != 0 ]; then
        die "Expected writable internal MMC."
    fi
    [ "${#expected_cid}" = 32 ] || die "Missing eMMC CID."
    [ "$(cat "$sys/device/cid")" = "$expected_cid" ] || die "Target changed."
    [ "$sectors" -ge 13000000 ] || die "Small eMMC."
    [ "$sectors" -le 17000000 ] || die "Large eMMC."
    [ "$(cat "$sys/size")" = "$sectors" ] || die "Target size changed."
    check_layout mmcblk1
}

read_emmc_geometry() {
    local sys=/sys/class/block/mmcblk1
    p1_start=$(cat "$sys/mmcblk1p1/start")
    p1_size=$(cat "$sys/mmcblk1p1/size")
    p2_start=$(cat "$sys/mmcblk1p2/start")
    p2_size=$(cat "$sys/mmcblk1p2/size")
}

# The pinned U-Boot reserves 16 MiB, manual repartitioning reserves 108 MiB.
check_emmc_geometry() {
    case "$p1_start:$p1_size:$p2_start" in
        32768:524288:557056|221184:524288:745472) ;;
        *) die "Unsupported eMMC layout." ;;
    esac
    [ "$p2_size" -gt 0 ] || die "Invalid root partition size."
    [ $((p2_start + p2_size)) -le "$1" ] || die "Root partition exceeds eMMC bounds."
}
