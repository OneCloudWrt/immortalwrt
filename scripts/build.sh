#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -euo pipefail
. config/versions.env
PROFILE=${PROFILE:-openclash}
LAN_IP=${LAN_IP:-192.168.1.250}
LAN_GW=${LAN_GW:-192.168.1.1}
export BUNDLE_CORE=${BUNDLE_CORE:-true}
if [[ $PROFILE == lite ]]; then BUNDLE_CORE=false; fi
[[ $BUNDLE_CORE == true || $BUNDLE_CORE == false ]]
[[ ! -e out ]] || { echo 'Move the previous out/ before building.'; exit 1; }
tag=$IMMORTAL_TAG-$REVISION-$PROFILE
if [[ -n ${GITHUB_OUTPUT:-} ]]; then echo "tag=$tag" >> "$GITHUB_OUTPUT"; fi
prepare() {
    git clone --depth 1 --branch "$IMMORTAL_TAG" https://github.com/immortalwrt/immortalwrt.git openwrt
    [[ $(git -C openwrt rev-parse HEAD) == "$IMMORTAL_COMMIT" ]]
    git -C openwrt apply "$PWD/patches/immortalwrt/001-autocore-meson8b-tempinfo.patch"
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
        # feeds refreshes any existing .config before package symbols are available.
        cp onecloud.config .config
        make defconfig
        grep -Fx "LINUX_VERSION-6.12 = .${KERNEL_VERSION##*.}" target/linux/generic/kernel-6.12
        required=(TARGET_amlogic_meson8b_DEVICE_thunder-onecloud TARGET_ROOTFS_EXT4FS
                  PACKAGE_autocore PACKAGE_bash PACKAGE_dosfstools PACKAGE_resize2fs PACKAGE_parted PACKAGE_e2fsprogs)
        if [[ $PROFILE == openclash ]]; then
            required+=(PACKAGE_luci-app-openclash PACKAGE_dnsmasq-full PACKAGE_kmod-tun PACKAGE_kmod-nft-tproxy)
        fi
        missing=0
        for key in "${required[@]}"; do
            if ! grep -Fxq "CONFIG_$key=y" .config; then
                echo "Missing after make defconfig ($PROFILE): CONFIG_$key=y" >&2
                missing=1
            fi
        done
        exit "$missing"
    )
}
case ${1:-all} in
    prepare) prepare; exit 0 ;;
    compile) test -s openwrt/.config ;;
    all) prepare ;;
    *) echo "Usage: scripts/build.sh [prepare|compile|all]" >&2; exit 2 ;;
esac
(
    cd openwrt
    make download -j"$(nproc)"
    make -j"$(nproc)" || make -j1 V=s
)
bin=openwrt/bin/targets/amlogic/meson8b
scripts/pack-emmc-burn.sh "$bin" out
cp "$bin"/*.manifest out/manifest.txt
grep '^autocore ' out/manifest.txt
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
