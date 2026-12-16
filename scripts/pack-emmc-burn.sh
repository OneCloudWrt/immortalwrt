#!/usr/bin/env bash
# Package compiled OpenWrt/ImmortalWrt raw eMMC image into:
#   1) Amlogic USB Burning Tool flashable image (*.burn.img.xz) using hzyitc/u-boot + hzyitc/AmlImg
#   2) Compressed raw disk image (*.img.gz) for dd / USB / SD flashing

set -euo pipefail

BIN_DIR="${1:-openwrt/bin/targets/amlogic/meson8b}"
OUT_DIR="${2:-out}"

. config/versions.env
AMLIMG_URL="https://github.com/hzyitc/AmlImg/releases/download/${AMLIMG_VER}/AmlImg_${AMLIMG_VER}_linux_amd64"
UBOOT_URL="https://github.com/hzyitc/u-boot/releases/download/${UBOOT_TAG}/eMMC.burn.img"

WORK_DIR="$(mktemp -d)"
trap 'rm -rf "$WORK_DIR"' EXIT
mkdir -p "$OUT_DIR"
shopt -s nullglob
images=("$BIN_DIR"/*emmc.img{,.gz})
[[ ${#images[@]} == 1 ]] || { echo "Expected exactly one raw image"; exit 1; }
RAW_SRC=${images[0]}

DISK_IMG="${WORK_DIR}/onecloud-emmc.img"
if [[ "$RAW_SRC" == *.gz ]]; then
    echo "Decompressing raw image: ${RAW_SRC}"
    gzip -dc "$RAW_SRC" > "$DISK_IMG"
else
    cp "$RAW_SRC" "$DISK_IMG"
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
for tool in /usr/sbin/install-to-emmc /usr/sbin/expand-rootfs /sbin/tempinfo /usr/libexec/platform/packet-steering.sh; do
    debugfs -R "stat $tool" "$root" | grep -Eq 'Mode: +0?755'
done
debugfs -R "cat /usr/share/rpcd/acl.d/luci-mod-status-autocore.json" "$root" | grep -F '"getTempInfo"' >/dev/null
debugfs -R "cat /etc/uci-defaults/99-onecloud-init" "$root" > "$WORK_DIR/init"
test -s "$WORK_DIR/init"
if grep -q '__LAN_' "$WORK_DIR/init"; then exit 1; fi
if [[ ${BUNDLE_CORE:-false} == true ]]; then
    debugfs -R "stat /etc/openclash/core/clash_meta" "$root" | grep -Eq 'Mode: +0?755'
    debugfs -R "dump /etc/openclash/core/clash_meta $WORK_DIR/meta" "$root"
    readelf -h "$WORK_DIR/meta" | grep -Eq 'Machine: +ARM$'
fi
img2simg "$boot" "$WORK_DIR/burn/boot.simg"
img2simg "$root" "$WORK_DIR/burn/rootfs.simg"

echo "Generating SHA1 verification files..."
echo -n "sha1sum $(sha1sum "${WORK_DIR}/burn/boot.simg" | awk '{print $1}')" > "${WORK_DIR}/burn/boot.VERIFY"
echo -n "sha1sum $(sha1sum "${WORK_DIR}/burn/rootfs.simg" | awk '{print $1}')" > "${WORK_DIR}/burn/rootfs.VERIFY"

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
gzip -n -9 -c "$DISK_IMG" > "${OUT_DIR}/immortalwrt-onecloud-emmc.img.gz"
