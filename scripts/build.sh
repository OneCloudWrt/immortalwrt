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
    echo "Set IB_TAG and IB_SHA256 in config/versions.env from the same OneCloud ImageBuilder build." >&2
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

if [[ -n ${IB_ARCHIVE:-} ]]; then
    cp "$IB_ARCHIVE" "$tmp/imagebuilder.tar.zst"
elif [[ $IB_TAG =~ ^run-([0-9]+)$ ]]; then
    gh run download "${BASH_REMATCH[1]}" --repo OneCloudWrt/imagebuilder --name imagebuilder --dir "$tmp"
else
    release="https://github.com/OneCloudWrt/imagebuilder/releases/download/$IB_TAG"
    curl -fsSL --retry 3 "$release/imagebuilder.tar.zst" -o "$tmp/imagebuilder.tar.zst"
fi
echo "$IB_SHA256  $tmp/imagebuilder.tar.zst" | sha256sum -c -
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
series=${IMMORTAL_TAG#v}
momo_archive="momo_arm_cortex-a5_vfpv4-openwrt-${series%.*}.tar.gz"
fetch "https://github.com/nikkinikki-org/OpenWrt-momo/releases/download/$MOMO_TAG/$momo_archive" \
    "$tmp/momo.tar.gz" "$MOMO_SHA256"
mkdir "$tmp/momo"
tar -xzf "$tmp/momo.tar.gz" -C "$tmp/momo"
make -C "$ib" _check_keys
# Pin all three APKs by path, even when an online feed offers the same names.
packages=()
while read -r package _; do
    case "$package" in
        ""|\#*) continue ;;
        momo|luci-app-momo|luci-i18n-momo-zh-cn)
            version=$(jq -er --arg name "$package" '.packages[$name]' "$tmp/momo/index.json")
            package="$tmp/momo/$package-$version.apk"
            "$ib/staging_dir/host/bin/apk" adbsign --allow-untrusted --sign "$ib/keys/local-private-key.pem" "$package"
            ;;
    esac
    packages+=("$package")
done < config/onecloud.config

args=(PROFILE=thunder-onecloud PACKAGES="${packages[*]}")
if [[ $target == image ]]; then
    args+=(FILES="$tmp/files" ROOTFS_PARTSIZE=128)
    tag=$IMMORTAL_TAG-${REVISION:-local}
    if [[ -n ${GITHUB_OUTPUT:-} ]]; then echo "tag=$tag" >> "$GITHUB_OUTPUT"; fi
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
for package in autocore ethtool kmod-tcp-bbr kmod-tun kmod-nft-tproxy dnsmasq-full kmod-dummy kmod-netlink-diag momo luci-app-momo luci-i18n-momo-zh-cn sing-box; do
    grep "^$package " "$manifest"
done
kernel=$(awk '$1=="kernel"{print $NF}' "$manifest")
if [[ $kernel != "$KERNEL_VERSION"~* || ! -s "$ib/packages/kernel-$kernel.apk" ]]; then
    echo "Expected kernel $KERNEL_VERSION with the ImageBuilder ABI, found $kernel" >&2
    exit 1
fi
momo=$(awk '$1=="luci-app-momo"{print $NF}' "$manifest")
[[ ${momo%%-*} == "${MOMO_TAG#v}" ]] || {
    echo "Expected Momo $MOMO_TAG, found $momo" >&2
    exit 1
}
sing_box=$(awk '$1=="sing-box"{print $NF}' "$manifest")
if [[ ! $sing_box =~ ^1\.([0-9]+)\. || ${BASH_REMATCH[1]} -lt 12 ]]; then
    echo "Expected sing-box 1.12 or newer, found $sing_box" >&2
    exit 1
fi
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
    --arg builder "$IB_TAG" --arg sing_box "$sing_box" \
    --arg ip "$LAN_IP" --arg gw "$LAN_GW" --arg built "$(date -u +%FT%TZ)" \
    --arg momo "$momo" \
    '{project:$project, upstream:$upstream, kernel:$kernel, tag:$tag, uboot:$uboot,
      imagebuilder:$builder, momo:$momo, sing_box:$sing_box,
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
