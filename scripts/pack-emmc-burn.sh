#!/usr/bin/env bash
# Package compiled OpenWrt/ImmortalWrt raw eMMC image into:
#   1) Amlogic USB Burning Tool flashable image (*.burn.img.xz) using hzyitc/u-boot + hzyitc/AmlImg
#   2) Compressed raw disk image (*.img.gz) for dd / USB / SD flashing

set -euo pipefail

BIN_DIR="${1:-openwrt/bin/targets/amlogic/meson8b}"
OUT_DIR="${2:-out}"

AMLIMG_VER="${AMLIMG_VER:-v0.3.1}"
AMLIMG_URL="https://github.com/hzyitc/AmlImg/releases/download/${AMLIMG_VER}/AmlImg_${AMLIMG_VER}_linux_amd64"
UBOOT_TAG="${UBOOT_TAG:-build-20221028-0940}"
UBOOT_URL="https://github.com/hzyitc/u-boot/releases/download/${UBOOT_TAG}/eMMC.burn.img"

WORK_DIR="$(mktemp -d)"
LOOP=""

cleanup() {
    set +e
    if [ -n "$LOOP" ]; then
        sudo losetup -d "$LOOP" 2>/dev/null
    fi
    sudo rm -rf "$WORK_DIR"
    set -e
}
trap cleanup EXIT

mkdir -p "$OUT_DIR"

# Locate raw emmc image produced by OpenWrt
RAW_SRC="$(find "$BIN_DIR" -maxdepth 1 -type f \( -name "*emmc.img.gz" -o -name "*emmc.img" \) | head -n 1)"
if [ -z "$RAW_SRC" ]; then
    echo "ERROR: Compiled OneCloud eMMC image not found in ${BIN_DIR}"
    ls -la "$BIN_DIR"
    exit 1
fi

DISK_IMG="${WORK_DIR}/onecloud-emmc.img"
if [[ "$RAW_SRC" == *.gz ]]; then
    echo "Decompressing raw image: ${RAW_SRC}"
    gzip -dc "$RAW_SRC" > "$DISK_IMG"
else
    cp "$RAW_SRC" "$DISK_IMG"
fi

echo "Downloading AmlImg (${AMLIMG_VER})..."
curl -fsSL --retry 3 -o "${WORK_DIR}/AmlImg" "$AMLIMG_URL"
chmod +x "${WORK_DIR}/AmlImg"

echo "Downloading hzyitc/u-boot-onecloud (${UBOOT_TAG})..."
curl -fsSL --retry 3 -o "${WORK_DIR}/uboot.img" "$UBOOT_URL"

echo "Unpacking U-Boot base burn image..."
mkdir -p "${WORK_DIR}/burn"
"${WORK_DIR}/AmlImg" unpack "${WORK_DIR}/uboot.img" "${WORK_DIR}/burn"

# Sanity check that unpacked base commands.txt contains DDR/bootloader entries
grep -q "^USB:DDR:" "${WORK_DIR}/burn/commands.txt"
grep -q "^PARTITION:bootloader:" "${WORK_DIR}/burn/commands.txt"

echo "Attaching raw disk image via losetup..."
LOOP="$(sudo losetup --find --show --partscan "$DISK_IMG")"
for _ in $(seq 1 10); do
    [ -e "${LOOP}p1" ] && [ -e "${LOOP}p2" ] && break
    sudo partprobe "$LOOP" 2>/dev/null || true
    sleep 1
done

if [ ! -e "${LOOP}p1" ] || [ ! -e "${LOOP}p2" ]; then
    echo "ERROR: Failed to detect partitions ${LOOP}p1 and ${LOOP}p2"
    sudo fdisk -l "$LOOP" || true
    exit 1
fi

echo "Checking ext4 rootfs integrity before sparse conversion..."
set +e
sudo e2fsck -fy "${LOOP}p2"
E2FSCK_RC=$?
set -e
if [ "$E2FSCK_RC" -gt 1 ]; then
    echo "ERROR: e2fsck failed with exit code ${E2FSCK_RC}"
    exit "$E2FSCK_RC"
fi

echo "Converting boot (p1) and rootfs (p2) partitions to Android sparse images..."
sudo img2simg "${LOOP}p1" "${WORK_DIR}/burn/boot.simg"
sudo img2simg "${LOOP}p2" "${WORK_DIR}/burn/rootfs.simg"
sudo chown "$(id -u):$(id -g)" "${WORK_DIR}/burn/boot.simg" "${WORK_DIR}/burn/rootfs.simg"

sudo losetup -d "$LOOP"
LOOP=""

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

echo "Compressing outputs..."
xz -9 --threads=0 -f "$BURN_IMG"
gzip -9 -c "$DISK_IMG" > "${OUT_DIR}/immortalwrt-onecloud-emmc.img.gz"

echo "Computing SHA256 checksums..."
(
    cd "$OUT_DIR"
    sha256sum \
        immortalwrt-onecloud-emmc.burn.img.xz \
        immortalwrt-onecloud-emmc.img.gz \
        > sha256sums.txt
)

ls -lh "$OUT_DIR"
