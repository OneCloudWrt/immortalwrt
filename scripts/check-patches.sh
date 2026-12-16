#!/usr/bin/env bash
set -euo pipefail
. config/versions.env
tree=$(mktemp -d)
trap 'rm -rf "$tree"' EXIT
file=package/emortal/autocore/Makefile
mkdir -p "$tree/$(dirname "$file")"
curl -fsSL --retry 3 "https://raw.githubusercontent.com/immortalwrt/immortalwrt/$IMMORTAL_COMMIT/$file" -o "$tree/$file"
git -C "$tree" apply --check "$PWD/patches/immortalwrt/001-autocore-meson8b-tempinfo.patch"

for file in drivers/pwm/pwm-meson.c drivers/mmc/core/mmc.c arch/arm/boot/dts/amlogic/Makefile; do
    mkdir -p "$tree/$(dirname "$file")"
    curl -fsSL --retry 3 "https://raw.githubusercontent.com/gregkh/linux/v$KERNEL_VERSION/$file" -o "$tree/$file"
done
for patch in "$PWD"/target/linux/amlogic/patches-6.12/*.patch; do
    git -C "$tree" apply --check "$patch"
    git -C "$tree" apply "$patch"
done
