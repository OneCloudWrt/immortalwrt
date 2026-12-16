#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -euo pipefail
. config/versions.env
PROFILE=${PROFILE:-openclash}
LAN_IP=${LAN_IP:-192.168.31.250}
LAN_GW=${LAN_GW:-192.168.31.1}
export BUNDLE_CORE=${BUNDLE_CORE:-true}
if [[ $PROFILE == lite ]]; then BUNDLE_CORE=false; fi
[[ $BUNDLE_CORE == true || $BUNDLE_CORE == false ]]
[[ ! -e out ]] || { echo 'Move the previous out/ before building.'; exit 1; }
tag=$IMMORTAL_TAG-$REVISION-$PROFILE
if [[ -n ${GITHUB_OUTPUT:-} ]]; then echo "tag=$tag" >> "$GITHUB_OUTPUT"; fi
git clone --depth 1 --branch "$IMMORTAL_TAG" https://github.com/immortalwrt/immortalwrt.git openwrt
[[ $(git -C openwrt rev-parse HEAD) == "$IMMORTAL_COMMIT" ]]
if [[ ${GITHUB_ACTIONS:-} == true ]]; then
    mkdir -p "$HOME/.cache/onecloud-dl"
    ln -s "$HOME/.cache/onecloud-dl" openwrt/dl
fi
python3 scripts/configure.py openwrt "$PROFILE" "$LAN_IP" "$LAN_GW"
if [[ $BUNDLE_CORE == true ]]; then
    core=openwrt/files/etc/openclash/core
    mkdir -p "$core"
    curl -fLSs --retry 3 "https://github.com/MetaCubeX/mihomo/releases/download/$MIHOMO_VER/mihomo-linux-armv7-$MIHOMO_VER.gz" -o openwrt/meta.gz
    echo "$MIHOMO_SHA256  openwrt/meta.gz" | sha256sum -c -
    gzip -dc openwrt/meta.gz > "$core/clash_meta"
    chmod 755 "$core/clash_meta"
fi
(
    cd openwrt
    ./scripts/feeds update -a
    ./scripts/feeds install -a
    make defconfig
    grep -Fx "LINUX_VERSION-6.12 = .${KERNEL_VERSION##*.}" target/linux/generic/kernel-6.12
    for key in TARGET_amlogic_meson8b_DEVICE_thunder-onecloud TARGET_ROOTFS_EXT4FS PACKAGE_bash PACKAGE_dosfstools PACKAGE_resize2fs PACKAGE_parted PACKAGE_e2fsprogs; do
        grep -Fx "CONFIG_$key=y" .config
    done
    if [[ $PROFILE == openclash ]]; then
        for pkg in luci-app-openclash dnsmasq-full kmod-tun kmod-nft-tproxy; do
            grep -Fx "CONFIG_PACKAGE_$pkg=y" .config
        done
    fi
    make download -j"$(nproc)"
    make -j"$(nproc)" || make -j1 V=s
)
bin=openwrt/bin/targets/amlogic/meson8b
scripts/pack-emmc-burn.sh "$bin" out
cp "$bin"/*.manifest out/manifest.txt
if [[ $PROFILE == openclash ]]; then
    grep '^luci-app-openclash ' out/manifest.txt
elif grep -q '^luci-app-openclash ' out/manifest.txt; then
    exit 1
fi
cp openwrt/.config out/config.txt
(cd openwrt && ./scripts/diffconfig.sh) > out/diffconfig.txt
cp openwrt/feeds.conf.default out/feeds.txt
cp config/versions.env out/versions.env
cp LICENSE NOTICE out/
jq -n --arg project "$(git rev-parse HEAD)" --arg upstream "$IMMORTAL_COMMIT" \
    --arg kernel "$KERNEL_VERSION" --arg tag "$tag" --arg uboot "$UBOOT_TAG" \
    --arg core "$MIHOMO_VER" --argjson bundle "$BUNDLE_CORE" \
    --arg ip "$LAN_IP" --arg gw "$LAN_GW" --arg built "$(date -u +%FT%TZ)" \
    --arg openclash "$(awk '$1=="luci-app-openclash"{print $NF}' out/manifest.txt)" \
    '{project:$project, upstream:$upstream, kernel:$kernel, tag:$tag, uboot:$uboot,
      mihomo:(if $bundle then $core else null end), openclash:$openclash,
      lan_ip:$ip, gateway:$gw, built_at:$built}' > out/build-info.json
(
    cd out
    for ext in burn.img.xz img.gz; do
        mv "immortalwrt-onecloud-emmc.$ext" "onecloud-$tag.$ext"
    done
    sha256sum ./* > sha256sums.txt
    sha256sum -c sha256sums.txt
)
