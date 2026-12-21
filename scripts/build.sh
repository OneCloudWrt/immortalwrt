#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -euo pipefail
. config/versions.env
LAN_IP=${LAN_IP:-192.168.1.250}
LAN_GW=${LAN_GW:-192.168.1.1}
[[ ! -e out ]] || { echo 'Move the previous out/ before building.'; exit 1; }
tag=$IMMORTAL_TAG-${REVISION:-local}
stage_start=$SECONDS
report_stage() {
    local elapsed=$((SECONDS - stage_start))
    printf '%s took %dm %02ds\n' "$1" "$((elapsed / 60))" "$((elapsed % 60))" |
        tee -a "${GITHUB_STEP_SUMMARY:-/dev/null}"
    stage_start=$SECONDS
}

prepare() {
    git clone --depth 1 --branch "$IMMORTAL_TAG" https://github.com/immortalwrt/immortalwrt.git openwrt
    [[ $(git -C openwrt rev-parse HEAD) == "$IMMORTAL_COMMIT" ]]
    if [[ ${GITHUB_ACTIONS:-} == true ]]; then
        mkdir -p "$HOME/.cache/onecloud-dl"
        ln -s "$HOME/.cache/onecloud-dl" openwrt/dl
    fi
    python3 scripts/configure.py openwrt "$LAN_IP" "$LAN_GW"
    core=openwrt/files/etc/openclash/core
    mkdir -p "$core"
    curl -fLSs --retry 3 "https://github.com/MetaCubeX/mihomo/releases/download/$MIHOMO_VER/mihomo-linux-armv7-$MIHOMO_VER.gz" -o openwrt/meta.gz
    echo "$MIHOMO_SHA256  openwrt/meta.gz" | sha256sum -c -
    gzip -dc openwrt/meta.gz > "$core/clash_meta"
    chmod 755 "$core/clash_meta"
    (
        cd openwrt
        ./scripts/feeds update -a
        # Replace only the plugin and refresh its dependency metadata before installation.
        git clone --depth 1 --branch "$OPENCLASH_TAG" https://github.com/vernesong/OpenClash.git OpenClash
        [[ $(git -C OpenClash rev-parse HEAD) == "$OPENCLASH_COMMIT" ]] || {
            echo "Unexpected OpenClash commit for $OPENCLASH_TAG" >&2
            exit 1
        }
        grep -Fx "PKG_VERSION:=${OPENCLASH_TAG#v}" OpenClash/luci-app-openclash/Makefile
        mv feeds/luci/applications/luci-app-openclash openclash-from-feed
        mv OpenClash/luci-app-openclash feeds/luci/applications/
        ./scripts/feeds update -i luci
        ./scripts/feeds install -a
        # feeds refreshes any existing .config before package symbols are available.
        cp ../config/onecloud.config .config
        make defconfig
        grep -Fx "LINUX_VERSION-6.12 = .${KERNEL_VERSION##*.}" target/linux/generic/kernel-6.12
        required=(TARGET_amlogic_meson8b_DEVICE_thunder-onecloud TARGET_ROOTFS_EXT4FS CCACHE
                  PACKAGE_autocore PACKAGE_bash PACKAGE_dosfstools PACKAGE_resize2fs
                  PACKAGE_parted PACKAGE_e2fsprogs PACKAGE_kmod-tcp-bbr PACKAGE_ethtool
                  PACKAGE_luci-app-openclash PACKAGE_dnsmasq-full PACKAGE_kmod-tun PACKAGE_kmod-nft-tproxy)
        missing=0
        for key in "${required[@]}"; do
            if ! grep -Fxq "CONFIG_$key=y" .config; then
                echo "Missing after make defconfig: CONFIG_$key=y" >&2
                missing=1
            fi
        done
        if grep -Fxq 'CONFIG_TARGET_IMAGES_GZIP=y' .config; then
            echo "Unexpected image compression after make defconfig" >&2
            missing=1
        fi
        exit "$missing"
    )
    report_stage "Source and feed preparation"
}
case ${1:-all} in
    prepare) prepare; exit 0 ;;
    compile) test -s openwrt/.config ;;
    all) prepare ;;
    *) echo "Usage: scripts/build.sh [prepare|compile|all]" >&2; exit 2 ;;
esac
if [[ -n ${GITHUB_OUTPUT:-} ]]; then echo "tag=$tag" >> "$GITHUB_OUTPUT"; fi
(
    cd openwrt
    make download -j8
    report_stage "Download"
    make -j"$(nproc)" || make -j1 V=s
    report_stage "Compilation and image generation"
    export CCACHE_DIR="$PWD/.ccache"
    {
        echo
        echo '~~~'
        staging_dir/host/bin/ccache --show-stats
        echo '~~~'
    } | tee -a "${GITHUB_STEP_SUMMARY:-/dev/null}"
    # Save objects with empty counters so the next run reports only its own hits.
    staging_dir/host/bin/ccache --zero-stats
)
bin=openwrt/bin/targets/amlogic/meson8b
stage_start=$SECONDS
scripts/pack-emmc-burn.sh "$bin" out
report_stage "Image checks, packaging and compression"
cp "$bin"/*.manifest out/manifest.txt
for package in autocore ethtool kmod-tcp-bbr luci-app-openclash; do
    grep "^$package " out/manifest.txt
done
openclash=$(awk '$1=="luci-app-openclash"{print $NF}' out/manifest.txt)
[[ ${openclash%%-*} == "${OPENCLASH_TAG#v}" ]] || {
    echo "Expected OpenClash $OPENCLASH_TAG, found $openclash" >&2
    exit 1
}
cp openwrt/.config out/config.txt
(cd openwrt && ./scripts/diffconfig.sh) > out/diffconfig.txt
cp openwrt/feeds.conf.default out/feeds.txt
cp config/versions.env out/versions.env
cp LICENSE NOTICE out/
jq -n --arg project "$(git rev-parse HEAD)" --arg upstream "$IMMORTAL_COMMIT" \
    --arg kernel "$KERNEL_VERSION" --arg tag "$tag" --arg uboot "$UBOOT_TAG" \
    --arg core "$MIHOMO_VER" \
    --arg ip "$LAN_IP" --arg gw "$LAN_GW" --arg built "$(date -u +%FT%TZ)" \
    --arg openclash "$openclash" \
    '{project:$project, upstream:$upstream, kernel:$kernel, tag:$tag, uboot:$uboot,
      mihomo:$core, openclash:$openclash,
      lan_ip:$ip, gateway:$gw, built_at:$built}' > out/build-info.json
(
    cd out
    for ext in burn.img.xz img.gz; do
        mv "immortalwrt-onecloud-emmc.$ext" "onecloud-$tag.$ext"
    done
    sha256sum "onecloud-$tag.burn.img.xz" "onecloud-$tag.img.gz" > sha256sums.txt
    sha256sum -c sha256sums.txt
)
