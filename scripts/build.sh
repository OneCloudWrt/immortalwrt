#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -euo pipefail
. config/versions.env
LAN_IP=${LAN_IP:-192.168.1.250}
LAN_GW=${LAN_GW:-192.168.1.1}
[[ ! -e out ]] || { echo 'Move the previous out/ before building.'; exit 1; }
tag=$IMMORTAL_TAG-${REVISION:-local}
if [[ -z "$IB_TAG" || ! "$IB_SHA256" =~ ^[0-9a-f]{64}$ ]]; then
    echo "Set IB_TAG and IB_SHA256 in config/versions.env from the same OneCloud ImageBuilder release." >&2
    exit 1
fi
if [[ -n ${GITHUB_OUTPUT:-} ]]; then echo "tag=$tag" >> "$GITHUB_OUTPUT"; fi
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
ib="$tmp/imagebuilder"
mkdir "$ib"
python3 scripts/configure.py "$tmp" "$LAN_IP" "$LAN_GW"

fetch() {
    curl -fsSL --retry 3 "$1" -o "$2"
    echo "$3  $2" | sha256sum -c -
}

fetch "https://github.com/OneCloudWrt/imagebuilder/releases/download/$IB_TAG/imagebuilder.tar.zst" \
    "$tmp/imagebuilder.tar.zst" "$IB_SHA256"
zstd -dc "$tmp/imagebuilder.tar.zst" | tar -xf - --strip-components=1 -C "$ib"
for key in IB_STANDALONE USE_APK TARGET_amlogic_meson8b_DEVICE_thunder-onecloud TARGET_ROOTFS_EXT4FS; do
    grep -Fx "CONFIG_$key=y" "$ib/.config" || { echo "Incompatible ImageBuilder: $key" >&2; exit 1; }
done

apk="luci-app-openclash-${OPENCLASH_TAG#v}.apk"
fetch "https://github.com/vernesong/OpenClash/releases/download/$OPENCLASH_TAG/$apk" \
    "$ib/packages/$apk" "$OPENCLASH_SHA256"
fetch "https://github.com/MetaCubeX/mihomo/releases/download/$MIHOMO_VER/mihomo-linux-armv7-$MIHOMO_VER.gz" \
    "$tmp/meta.gz" "$MIHOMO_SHA256"
core="$tmp/files/etc/openclash/core"
mkdir -p "$core"
gzip -dc "$tmp/meta.gz" > "$core/clash_meta"
chmod 755 "$core/clash_meta"

packages=$(awk 'NF && $1 !~ /^#/ {print $1}' config/onecloud.config | paste -sd ' ' -)
make -C "$ib" image PROFILE=thunder-onecloud PACKAGES="$packages" FILES="$tmp/files"
bin="$ib/bin/targets/amlogic/meson8b"
mkdir out
cp "$bin"/*.manifest out/manifest.txt
for package in autocore ethtool kmod-tcp-bbr kmod-tun kmod-nft-tproxy dnsmasq-full luci-app-openclash; do
    grep "^$package " out/manifest.txt
done
kernel=$(awk '$1=="kernel"{print $NF}' out/manifest.txt)
case "$kernel" in
    "$KERNEL_VERSION"|"$KERNEL_VERSION"[-~.]*) ;;
    *) echo "Expected kernel $KERNEL_VERSION, found $kernel" >&2; exit 1 ;;
esac
openclash=$(awk '$1=="luci-app-openclash"{print $NF}' out/manifest.txt)
[[ ${openclash%%-*} == "${OPENCLASH_TAG#v}" ]] || {
    echo "Expected OpenClash $OPENCLASH_TAG, found $openclash" >&2
    exit 1
}
scripts/pack-emmc-burn.sh "$bin" out
cp "$ib/.config" out/config.txt
cp config/onecloud.config out/packages.txt
cp config/versions.env out/versions.env
cp LICENSE NOTICE out/
jq -n --arg project "$(git rev-parse HEAD)" --arg upstream "$IMMORTAL_COMMIT" \
    --arg kernel "$KERNEL_VERSION" --arg tag "$tag" --arg uboot "$UBOOT_TAG" \
    --arg builder "$IB_TAG" --arg core "$MIHOMO_VER" \
    --arg ip "$LAN_IP" --arg gw "$LAN_GW" --arg built "$(date -u +%FT%TZ)" \
    --arg openclash "$openclash" \
    '{project:$project, upstream:$upstream, kernel:$kernel, tag:$tag, uboot:$uboot,
      imagebuilder:$builder, mihomo:$core, openclash:$openclash,
      lan_ip:$ip, gateway:$gw, built_at:$built}' > out/build-info.json
(
    cd out
    for ext in burn.img.xz img.gz; do
        mv "immortalwrt-onecloud-emmc.$ext" "onecloud-$tag.$ext"
    done
    sha256sum "onecloud-$tag.burn.img.xz" "onecloud-$tag.img.gz" > sha256sums.txt
    sha256sum -c sha256sums.txt
)
