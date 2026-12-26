#!/usr/bin/env bash
# Package compiled OpenWrt/ImmortalWrt raw eMMC image into:
#   1) Amlogic USB Burning Tool flashable image (*.burn.img.xz) using hzyitc/u-boot + hzyitc/AmlImg
#   2) Compressed raw disk image (*.img.gz) for dd / USB / SD flashing
#   3) LuCI sysupgrade archive for existing eMMC installations

set -euo pipefail

BIN_DIR="${1:-openwrt/bin/targets/amlogic/meson8b}"
OUT_DIR="${2:-out}"
fwtool=$(realpath "${3:-openwrt/staging_dir/host/bin/fwtool}")

. config/versions.env
AMLIMG_URL="https://github.com/hzyitc/AmlImg/releases/download/${AMLIMG_VER}/AmlImg_${AMLIMG_VER}_linux_amd64"
UBOOT_URL="https://github.com/hzyitc/u-boot/releases/download/${UBOOT_TAG}/eMMC.burn.img"

WORK_DIR="$(mktemp -d)"
trap 'rm -rf "$WORK_DIR"' EXIT
mkdir -p "$OUT_DIR"
shopt -s nullglob
images=("$BIN_DIR"/*emmc.img{,.gz})
[[ ${#images[@]} == 1 ]] || { echo "Expected exactly one raw image"; exit 1; }
DISK_IMG=${images[0]}
if [[ "$DISK_IMG" == *.gz ]]; then
    gzip -dc "$DISK_IMG" > "$WORK_DIR/onecloud-emmc.img"
    DISK_IMG="$WORK_DIR/onecloud-emmc.img"
fi

echo "Downloading AmlImg (${AMLIMG_VER})..."
curl -fsSL --retry 3 -o "${WORK_DIR}/AmlImg" "$AMLIMG_URL"
echo "$AMLIMG_SHA256  $WORK_DIR/AmlImg" | sha256sum -c -
chmod +x "${WORK_DIR}/AmlImg"

echo "Downloading hzyitc/u-boot-onecloud (${UBOOT_TAG})..."
curl -fsSL --retry 3 -o "${WORK_DIR}/uboot.img" "$UBOOT_URL"

echo "$UBOOT_SHA256  $WORK_DIR/uboot.img" | sha256sum -c -
echo "Unpacking U-Boot base burn image..."
mkdir -p "${WORK_DIR}/burn"
"${WORK_DIR}/AmlImg" unpack "${WORK_DIR}/uboot.img" "${WORK_DIR}/burn"

# Sanity check that unpacked base commands.txt contains DDR/bootloader entries
grep -q "^USB:DDR:" "${WORK_DIR}/burn/commands.txt"
grep -q "^PARTITION:bootloader:" "${WORK_DIR}/burn/commands.txt"

python3 scripts/split-image.py "$DISK_IMG" "$WORK_DIR"
boot=$WORK_DIR/boot
root=$WORK_DIR/rootfs
fsck.fat -n "$boot"
[[ $(blkid -p -s VERSION -o value "$boot") == FAT32 ]]
for item in boot.scr uImage dtb; do
    mcopy -i "$boot" "::$item" "$WORK_DIR/$item"
    test -s "$WORK_DIR/$item"
done
e2fsck -fn "$root"
for tool in /usr/bin/sing-box /usr/sbin/install-to-emmc /usr/sbin/expand-rootfs /sbin/cpuinfo /usr/libexec/platform/packet-steering.sh /etc/init.d/momo /etc/init.d/onecloud-watchdog; do
    debugfs -R "stat $tool" "$root" | grep -Eq 'Mode: +0?755'
done
debugfs -R "cat /usr/share/rpcd/acl.d/luci-mod-status-autocore.json" "$root" | grep -F '"getCPUInfo"' >/dev/null
debugfs -R "cat /etc/uci-defaults/99-onecloud-init" "$root" > "$WORK_DIR/init"
test -s "$WORK_DIR/init"
if grep -q '__LAN_' "$WORK_DIR/init"; then exit 1; fi
debugfs -R "dump /usr/bin/sing-box $WORK_DIR/sing-box" "$root"
core=${4:?Missing reference sing-box binary}
cmp "$core" "$WORK_DIR/sing-box"
readelf -h "$WORK_DIR/sing-box" | grep -Eq 'Machine: +ARM$'
# debugfs dump does not preserve the executable bit. Run the identical original.
echo "Checking sing-box version and features under QEMU"
qemu-arm "$core" version | tee "$WORK_DIR/version"
grep -Fx "sing-box version $SING_BOX_VERSION" "$WORK_DIR/version"
grep -w with_naive_outbound "$WORK_DIR/version"
grep -w with_clash_api "$WORK_DIR/version"
debugfs -R "dump /lib/upgrade/platform.sh $WORK_DIR/platform.sh" "$root"
cmp files/lib/upgrade/platform.sh "$WORK_DIR/platform.sh"
(
    # Exercise the same package checks LuCI will run before publishing.
    . files/usr/lib/onecloud-disk.sh
    . files/lib/upgrade/platform.sh
    cd "$WORK_DIR"
    pigz -n -9 -c rootfs > rootfs.gz
    sha256sum boot.scr uImage dtb rootfs.gz > CONTROL
    tar --format=ustar --transform='s,^,sysupgrade-thunder_onecloud/,' \
        -cf sysupgrade.tar CONTROL boot.scr uImage dtb rootfs.gz
    echo '{"metadata_version":"1.1","compat_version":"1.0","supported_devices":["thunder,onecloud"]}' > metadata.json
    "$fwtool" -I metadata.json sysupgrade.tar
    "$fwtool" -i extracted.json sysupgrade.tar
    cmp metadata.json extracted.json
    mkdir validate
    onecloud_unpack sysupgrade.tar validate
    onecloud_check_root validate
    gzip -dc validate/rootfs.gz | cmp - rootfs
)
mv "$WORK_DIR/sysupgrade.tar" "$OUT_DIR/immortalwrt-onecloud-emmc.sysupgrade.tar"

img2simg "$boot" "$WORK_DIR/burn/boot.simg"
img2simg "$root" "$WORK_DIR/burn/rootfs.simg"

echo "Generating SHA1 verification files..."
for part in boot rootfs; do
    digest=$(sha1sum "$WORK_DIR/burn/$part.simg")
    printf 'sha1sum %s' "${digest%% *}" > "$WORK_DIR/burn/$part.VERIFY"
done

# IMPORTANT: APPEND (>>) to preserve U-Boot / DDR / resource commands unpacked from uboot.img
cat <<'EOF' >> "${WORK_DIR}/burn/commands.txt"
PARTITION:boot:sparse:boot.simg
VERIFY:boot:normal:boot.VERIFY
PARTITION:rootfs:sparse:rootfs.simg
VERIFY:rootfs:normal:rootfs.VERIFY
EOF

echo "Final burn/commands.txt:"
cat "${WORK_DIR}/burn/commands.txt"

BURN_IMG="${OUT_DIR}/immortalwrt-onecloud-emmc.burn.img"
echo "Packing Amlogic USB Burning Tool image: ${BURN_IMG}"
"${WORK_DIR}/AmlImg" pack "$BURN_IMG" "${WORK_DIR}/burn"

mkdir "$WORK_DIR/check"
"$WORK_DIR/AmlImg" unpack "$BURN_IMG" "$WORK_DIR/check"
for part in boot rootfs; do
    cmp "$WORK_DIR/burn/$part.simg" "$WORK_DIR/check/"*."$part".PARTITION.sparse
    cmp "$WORK_DIR/burn/$part.VERIFY" "$WORK_DIR/check/"*."$part".VERIFY
done
echo "Compressing outputs..."
xz -9 --threads=0 -f "$BURN_IMG"
pigz -n -9 -c "$DISK_IMG" > "${OUT_DIR}/immortalwrt-onecloud-emmc.img.gz"
