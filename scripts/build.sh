#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -euo pipefail
. config/versions.env
LAN_IP=${LAN_IP:-192.168.1.250}
LAN_GW=${LAN_GW:-192.168.1.1}
target=image
if (( $# )); then
    [[ $# == 1 && $1 == --check-packages ]] || { echo "Usage: $0 [--check-packages]" >&2; exit 2; }
    target=manifest
fi
if [[ $target == image && -e out ]]; then
    echo 'Move the previous out/ before building.' >&2
    exit 1
fi
if [[ -z "$IB_TAG" || ! "$IB_SHA256" =~ ^[0-9a-f]{64}$ ]]; then
    echo "Set IB_TAG and IB_SHA256 in config/versions.env from the same OneCloud ImageBuilder release." >&2
    exit 1
fi
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
ib="$tmp/imagebuilder"
mkdir "$ib"
if [[ $target == image ]]; then
    python3 scripts/configure.py "$tmp" "$LAN_IP" "$LAN_GW"
fi

fetch() {
    curl -fsSL --retry 3 "$1" -o "$2"
    echo "$3  $2" | sha256sum -c -
}

release="https://github.com/OneCloudWrt/imagebuilder/releases/download/$IB_TAG"
fetch "$release/imagebuilder.tar.zst" \
    "$tmp/imagebuilder.tar.zst" "$IB_SHA256"
zstd -dc "$tmp/imagebuilder.tar.zst" | tar -xf - --strip-components=1 -C "$ib"
for key in USE_APK SIGNATURE_CHECK TARGET_amlogic_meson8b_DEVICE_thunder-onecloud TARGET_ROOTFS_EXT4FS; do
    grep -Fx "CONFIG_$key=y" "$ib/.config" || { echo "Incompatible ImageBuilder: $key" >&2; exit 1; }
done

grep -q '/luci/packages.adb$' "$ib/repositories" || { echo 'Missing APK repositories' >&2; exit 1; }
# Parse only the expected fields. Never source downloaded shell code.
IMMORTAL_TAG=$(sed -n 's/^IMMORTAL_TAG=//p' "$ib/versions.env")
IMMORTAL_COMMIT=$(sed -n 's/^IMMORTAL_COMMIT=//p' "$ib/versions.env")
KERNEL_VERSION=$(sed -n 's/^KERNEL_VERSION=//p' "$ib/versions.env")
if [[ ! $IMMORTAL_TAG =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ||
      ! $IMMORTAL_COMMIT =~ ^[0-9a-f]{40}$ ||
      ! $KERNEL_VERSION =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    echo 'Invalid ImageBuilder version metadata' >&2
    exit 1
fi
apk="luci-app-openclash-${OPENCLASH_TAG#v}.apk"
fetch "https://github.com/vernesong/OpenClash/releases/download/$OPENCLASH_TAG/$apk" \
    "$tmp/$apk" "$OPENCLASH_SHA256"
# Sign only the checksum-verified APK with this build's temporary key.
# An explicit path pins the file even if LuCI offers the same name and version.
make -C "$ib" _check_keys
"$ib/staging_dir/host/bin/apk" adbsign --allow-untrusted --sign "$ib/keys/local-private-key.pem" "$tmp/$apk"
packages=$(awk -v file="$tmp/$apk" 'NF && $1 !~ /^#/ {print ($1 == "luci-app-openclash" ? file : $1)}' \
    config/onecloud.config | paste -sd ' ' -)

args=(PROFILE=thunder-onecloud PACKAGES="$packages")
if [[ $target == image ]]; then
    args+=(FILES="$tmp/files")
    tag=$IMMORTAL_TAG-${REVISION:-local}
    if [[ -n ${GITHUB_OUTPUT:-} ]]; then echo "tag=$tag" >> "$GITHUB_OUTPUT"; fi

    fetch "https://github.com/MetaCubeX/mihomo/releases/download/$MIHOMO_VER/mihomo-linux-armv7-$MIHOMO_VER.gz" \
        "$tmp/meta.gz" "$MIHOMO_SHA256"
    core="$tmp/files/etc/openclash/core"
    mkdir -p "$core"
    gzip -dc "$tmp/meta.gz" > "$core/clash_meta"
    chmod 755 "$core/clash_meta"

    # Upstream provides no APK. Install the four files from its package Makefile.
    fetch "https://codeload.github.com/longzoe/luci-app-naive/tar.gz/$LUCI_NAIVE_COMMIT" \
        "$tmp/naive.tar.gz" "$LUCI_NAIVE_SHA256"
    naive="$tmp/luci-app-naive"
    mkdir "$naive"
    tar -xzf "$tmp/naive.tar.gz" --strip-components=2 -C "$naive" "luci-app-naive-$LUCI_NAIVE_COMMIT/luci-app-naive"
    luci="$tmp/files/usr/lib/lua/luci"
    mkdir -p "$luci/controller" "$luci/model/cbi/naive" "$tmp/files/etc/init.d" "$tmp/files/etc/config"
    install -m 644 "$naive/luasrc/controller/naive.lua" "$luci/controller/"
    install -m 644 "$naive/luasrc/model/cbi/naive/config.lua" "$luci/model/cbi/naive/"
    install -m 755 "$naive/root/etc/init.d/naive" "$tmp/files/etc/init.d/"
    install -m 600 "$naive/root/etc/config/naive" "$tmp/files/etc/config/"
fi

make -C "$ib" "$target" "${args[@]}" \
    2>&1 | tee "$tmp/build.log"
if grep -E '(^|[[:space:]])ERROR:' "$tmp/build.log"; then exit 1; fi
test -s "$ib/packages/packages.adb"
bin="$ib/bin/targets/amlogic/meson8b"
manifest="$tmp/manifest.txt"
if [[ $target == manifest ]]; then
    grep -E '^[^ ]+ - [^ ]+$' "$tmp/build.log" > "$manifest"
else
    cp "$bin"/*.manifest "$manifest"
fi
for package in autocore ethtool kmod-tcp-bbr kmod-tun kmod-nft-tproxy dnsmasq-full luci-app-openclash naiveproxy luci-compat; do
    grep "^$package " "$manifest"
done
kernel=$(awk '$1=="kernel"{print $NF}' "$manifest")
if [[ $kernel != "$KERNEL_VERSION"~* || ! -s "$ib/packages/kernel-$kernel.apk" ]]; then
    echo "Expected kernel $KERNEL_VERSION with the ImageBuilder ABI, found $kernel" >&2
    exit 1
fi
openclash=$(awk '$1=="luci-app-openclash"{print $NF}' "$manifest")
[[ ${openclash%%-*} == "${OPENCLASH_TAG#v}" ]] || {
    echo "Expected OpenClash $OPENCLASH_TAG, found $openclash" >&2
    exit 1
}
if [[ $target == manifest ]]; then exit 0; fi

mkdir out
cp "$manifest" out/manifest.txt
scripts/pack-emmc-burn.sh "$bin" out "$ib/staging_dir/host/bin/fwtool"
cp "$ib/.config" out/config.txt
cp config/onecloud.config out/packages.txt
cat config/versions.env "$ib/versions.env" > out/versions.env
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
    images=()
    for ext in burn.img.xz img.gz sysupgrade.tar; do
        images+=("onecloud-$tag.$ext")
        mv "immortalwrt-onecloud-emmc.$ext" "onecloud-$tag.$ext"
    done
    sha256sum "${images[@]}" > sha256sums.txt
    sha256sum -c sha256sums.txt
)
