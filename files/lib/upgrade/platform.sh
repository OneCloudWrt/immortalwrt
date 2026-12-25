# SPDX-License-Identifier: GPL-2.0-only
# Sourced by ImmortalWrt's validator, sysupgrade, stage2 and do_stage2.
# shellcheck disable=SC2034
REQUIRE_IMAGE_METADATA=1
ONECLOUD_ROOT_BYTES=$((128 * 1024 * 1024))
ONECLOUD_TOOLS="gunzip sha256sum cmp e2fsck resize2fs strings"
RAMFS_COPY_BIN="${RAMFS_COPY_BIN:-} $ONECLOUD_TOOLS"
RAMFS_COPY_DATA="${RAMFS_COPY_DATA:-} /usr/lib/onecloud-disk.sh"

onecloud_target() {
    local sys=/sys/class/block/mmcblk1 node dev holders total cid
    local p1_start p1_size p2_start p2_size
    [ "$(cat /tmp/sysinfo/board_name)" = thunder,onecloud ] || die "Wrong board"
    cid=$(cat "$sys/device/cid")
    total=$(cat "$sys/size")
    check_emmc "$cid" "$total"
    read_emmc_geometry
    check_emmc_geometry "$total"
    [ "$p2_size" -ge $((ONECLOUD_ROOT_BYTES / 512)) ] || die "Root partition too small"
    for node in mmcblk1 mmcblk1p1 mmcblk1p2; do
        [ -b "/dev/$node" ] || die "Missing $node"
        [ "$(cat "/sys/class/block/$node/ro")" = 0 ] ||
            die "Missing or read-only $node"
        dev=$(cat "/sys/class/block/$node/dev")
        [ -n "$dev" ] || die "Missing device number"
        holders=$(ls -A "/sys/class/block/$node/holders") || die "Cannot inspect $node"
        [ -z "$holders" ] || die "$node in use"
        if [ "$1" = running ] && [ "$node" = mmcblk1p2 ]; then
            awk -v d="$dev" '$3 == d && $5 == "/" && / - ext4 / {ok=1} END {exit !ok}' /proc/self/mountinfo ||
                die "Boot from internal eMMC first"
        else
            awk -v d="$dev" '$3 == d {exit 1}' /proc/self/mountinfo || die "$node mounted"
        fi
    done
    awk 'NR > 1 && $1 !~ /^\/dev\/zram[0-9]+$/ {exit 1}' /proc/swaps || die "Disable disk swap"
    echo "$cid:$p1_start:$p1_size:$p2_start:$p2_size:$total"
}

onecloud_file_bytes() {
    local bytes
    [ -f "$1" ] || die "Expected a regular file"
    # BusyBox: read only the numeric size field, never parse the filename.
    # shellcheck disable=SC2012
    bytes=$(ls -Lln -- "$1" | awk '{print $5; exit}') || die "Cannot measure firmware"
    case "$bytes" in
        ''|*[!0-9]*) die "Cannot measure firmware" ;;
    esac
    echo "$bytes"
}

# Never unpack user-supplied paths. Only copy the expected members to regular files.
onecloud_unpack() {
    local image="$1" dir="$2" member list
    [ "$(onecloud_file_bytes "$image")" -le 134217728 ] || die "Firmware too large"
    list=$(tar -tf "$image") || die "Invalid sysupgrade tar"
    [ "$(printf '%s\n' "$list" | LC_ALL=C sort)" = "sysupgrade-thunder_onecloud/CONTROL
sysupgrade-thunder_onecloud/boot.scr
sysupgrade-thunder_onecloud/dtb
sysupgrade-thunder_onecloud/rootfs.gz
sysupgrade-thunder_onecloud/uImage" ] || die "Expected a OneCloud sysupgrade.tar"
    for member in CONTROL boot.scr uImage dtb rootfs.gz; do
        tar -xOf "$image" "sysupgrade-thunder_onecloud/$member" > "$dir/$member" ||
            die "Cannot read $member"
        [ -s "$dir/$member" ] || die "Empty $member"
    done
    (cd "$dir" && sha256sum boot.scr uImage dtb rootfs.gz > actual && cmp actual CONTROL) ||
        die "Firmware checksum mismatch"
    [ "$(hexdump -n 4 -e '4/1 "%02x"' "$dir/dtb")" = d00dfeed ] || die "Invalid DTB"
    strings "$dir/dtb" > "$dir/compatible"
    # The FDT property header can end in a printable byte before the first string.
    grep -q 'thunder,onecloud$' "$dir/compatible" || die "Wrong DTB"
    for member in boot.scr uImage; do
        [ "$(hexdump -n 4 -e '4/1 "%02x"' "$dir/$member")" = 27051956 ] || die "Invalid $member"
    done
}

# Fast header and trailer check for procd's synchronous preflight.
# Keep full decompression in stage2 so procd can service the watchdog.
onecloud_check_root_header() {
    local dir="$1" expected isize magic
    [ "$(hexdump -n 2 -e '2/1 "%02x"' "$dir/rootfs.gz")" = 1f8b ] || die "Invalid gzip header"
    expected=$(printf '%08x' "$ONECLOUD_ROOT_BYTES" | sed 's/\(..\)\(..\)\(..\)\(..\)/\4\3\2\1/')
    isize=$(tail -c 4 "$dir/rootfs.gz" | hexdump -n 4 -e '4/1 "%02x"')
    [ "$isize" = "$expected" ] || die "Wrong root image size"
    magic=$(set +o pipefail; gunzip -c < "$dir/rootfs.gz" | dd bs=1 skip=1080 count=2 2>/dev/null | hexdump -n 2 -e '2/1 "%02x"')
    [ "$magic" = 53ef ] || die "Invalid ext4 image"
}

onecloud_check_root() {
    local dir="$1" mib status
    onecloud_check_root_header "$dir"
    mib=$((ONECLOUD_ROOT_BYTES / 1048576))
    # Bound decompression and propagate gzip CRC errors even at the expected size.
    status=$(set -o pipefail; gunzip -c < "$dir/rootfs.gz" | dd bs=1M iflag=fullblock count="$((mib + 1))" of=/dev/null 2>&1) ||
        die "Invalid gzip stream"
    printf '%s\n' "$status" | grep -Fx "${mib}+0 records in" >/dev/null ||
        die "Wrong root image size"
}

onecloud_check_space() {
    local bytes kib
    bytes=$(onecloud_file_bytes "$1")
    kib=$(((bytes + 1023) / 1024))
    awk '$5 == "/tmp" && / - tmpfs / {ok=1} END {exit !ok}' /proc/self/mountinfo ||
        die "Expected /tmp in RAM"
    awk -v kib="$kib" '$1 == "MemAvailable:" {ok=($2 > kib + 131072)} END {exit !ok}' /proc/meminfo ||
        die "Insufficient memory"
    # Allow room for the extracted payload and stage2 ramfs.
    df -Pk /tmp | awk -v kib="$kib" 'END {exit !(NR > 1 && $4 > kib + 16384)}' ||
        die "Insufficient space in /tmp"
}

platform_check_image() {
    (
        set -e
        . /usr/lib/onecloud-disk.sh
        onecloud_target running >/dev/null
        for tool in mktemp $ONECLOUD_TOOLS; do
            command -v "$tool" >/dev/null || die "Missing $tool"
        done
        onecloud_check_space "$1"
        dir=$(mktemp -d /tmp/onecloud-check.XXXXXX)
        trap 'rm -rf "$dir"' EXIT
        onecloud_unpack "$1" "$dir"
        onecloud_check_root_header "$dir"
    )
    # validate_firmware_image treats 74 as non-forceable.
    # shellcheck disable=SC2181
    [ "$?" = 0 ] || return 74
}

platform_pre_upgrade() {
    # stage2 still runs on the old root. Load FAT support before pivoting.
    (
        set -e
        . /usr/lib/onecloud-disk.sh
        onecloud_check_space "$1"
        umask 077
        mkdir /tmp/onecloud-upgrade
        onecloud_target running > /tmp/onecloud-upgrade/identity
        mount -t vfat -o ro /dev/mmcblk1p1 /tmp/onecloud-upgrade
        umount /tmp/onecloud-upgrade
    )
    # shellcheck disable=SC2181
    [ "$?" = 0 ] || exit 1
}

onecloud_flash() {
    local image="$1" dir=/tmp/onecloud-upgrade root=/dev/mmcblk1p2 file
    . /usr/lib/onecloud-disk.sh
    awk '$5 == "/" && / - (tmpfs|ramfs) / {ok=1} END {exit !ok}' /proc/self/mountinfo ||
        die "Not running from RAM"
    onecloud_target detached > "$dir/current"
    cmp "$dir/identity" "$dir/current" || die "Target changed"
    onecloud_unpack "$image" "$dir"
    onecloud_check_root "$dir"
    if [ -n "$UPGRADE_BACKUP" ]; then
        tar -tzf "$UPGRADE_BACKUP" >/dev/null || die "Unreadable configuration backup"
    fi

    mkdir "$dir/boot" "$dir/root"
    mount -t vfat /dev/mmcblk1p1 "$dir/boot"
    for file in boot.scr uImage dtb; do
        [ -f "$dir/boot/$file" ] || die "Invalid boot target: $file"
        cp "$dir/$file" "$dir/boot/$file.new"
        cmp "$dir/$file" "$dir/boot/$file.new"
    done
    sync
    gunzip -c < "$dir/rootfs.gz" | dd of="$root" bs=1M iflag=fullblock count="$((ONECLOUD_ROOT_BYTES / 1048576))" conv=fsync
    # Compare the raw image before any filesystem metadata changes.
    gunzip -c < "$dir/rootfs.gz" | cmp -s -n "$ONECLOUD_ROOT_BYTES" - "$root"
    e2fsck -fp "$root" || [ "$?" = 1 ] || die "Root filesystem check failed"
    resize2fs "$root"
    mount -t ext4 "$root" "$dir/root"
    [ -x "$dir/root/sbin/init" ] || die "Missing init"
    [ -s "$dir/root/lib/upgrade/platform.sh" ] ||
        die "Incomplete root filesystem"
    if [ -n "$UPGRADE_BACKUP" ]; then
        cp "$UPGRADE_BACKUP" "$dir/root/sysupgrade.tgz"
        chmod 600 "$dir/root/sysupgrade.tgz"
    fi
    sync
    umount "$dir/root"
    for file in uImage dtb boot.scr; do
        mv -f "$dir/boot/$file.new" "$dir/boot/$file"
        cmp "$dir/$file" "$dir/boot/$file" || die "Failed to replace $file"
    done
    sync
    umount "$dir/boot"
}

platform_do_upgrade() {
    # do_stage2 otherwise prints success and reboots even after a failed hook.
    (
        set -e
        set -o pipefail
        onecloud_flash "$1"
    )
    # shellcheck disable=SC2181
    [ "$?" = 0 ] || exit 1
}
