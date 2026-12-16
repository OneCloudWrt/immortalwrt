#!/usr/bin/env bash
set -euo pipefail
. config/versions.env
tree=$(mktemp -d)
trap 'rm -rf "$tree"' EXIT
file=package/emortal/autocore/Makefile
mkdir -p "$tree/$(dirname "$file")"
curl -fsSL --retry 3 --retry-all-errors "https://raw.githubusercontent.com/immortalwrt/immortalwrt/$IMMORTAL_COMMIT/$file" -o "$tree/$file"
git -C "$tree" apply --check "$PWD/patches/immortalwrt/001-autocore-meson8b-tempinfo.patch"

# Match the LuCI revision selected by the pinned ImmortalWrt release.
curl -fsSL --retry 3 --retry-all-errors "https://raw.githubusercontent.com/immortalwrt/immortalwrt/$IMMORTAL_COMMIT/feeds.conf.default" -o "$tree/feeds.conf.default"
luci_commit=$(awk '$2 == "luci" { split($3, parts, /\^/); print parts[2] }' "$tree/feeds.conf.default")
[[ $luci_commit =~ ^[0-9a-f]{40}$ ]] || { echo "Missing pinned LuCI commit" >&2; exit 1; }
file=applications/luci-app-openclash/root/usr/share/openclash/openclash.sh
mkdir -p "$tree/$(dirname "$file")"
curl -fsSL --retry 3 --retry-all-errors "https://raw.githubusercontent.com/immortalwrt/luci/$luci_commit/$file" -o "$tree/$file"
git -C "$tree" apply --check "$PWD/patches/luci/001-start-first-subscription.patch"

for file in drivers/pwm/pwm-meson.c drivers/mmc/core/mmc.c arch/arm/boot/dts/amlogic/Makefile; do
    mkdir -p "$tree/$(dirname "$file")"
    curl -fsSL --retry 3 --retry-all-errors "https://raw.githubusercontent.com/gregkh/linux/v$KERNEL_VERSION/$file" -o "$tree/$file"
done
for patch in "$PWD"/target/linux/amlogic/patches-6.12/*.patch; do
    git -C "$tree" apply --check "$patch"
    git -C "$tree" apply "$patch"
done
