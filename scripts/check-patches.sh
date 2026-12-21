#!/usr/bin/env bash
set -euo pipefail
. config/versions.env
tree=$(mktemp -d)
trap 'rm -rf "$tree"' EXIT

for file in kernel/sched/cpufreq_schedutil.c drivers/pwm/pwm-meson.c drivers/mmc/core/mmc.c arch/arm/boot/dts/amlogic/Makefile; do
    mkdir -p "$tree/$(dirname "$file")"
    curl -fsSL --retry 3 --retry-all-errors "https://raw.githubusercontent.com/gregkh/linux/v$KERNEL_VERSION/$file" -o "$tree/$file"
done
for patch in "$PWD"/target/linux/amlogic/patches-6.12/*.patch; do
    git -C "$tree" apply "$patch"
done
