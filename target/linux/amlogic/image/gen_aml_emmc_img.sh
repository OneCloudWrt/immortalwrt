#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
#
# Copyright (C) 2017 OpenWrt.org

set -eu

[ $# -eq 5 ] || {
    echo "SYNTAX: $0 <file> <bootfs image> <rootfs image> <bootfs size> <rootfs size>"
    exit 1
}

OUTPUT="$1"
BOOTFS="$2"
ROOTFS="$3"
BOOTFSSIZE="$4"
ROOTFSSIZE="$5"

head=4
sect=2048

layout=$(ptgen -o "$OUTPUT" -h $head -s $sect -l 4096 -t c -p "${BOOTFSSIZE}M" -t 83 -p "${ROOTFSSIZE}M")

# ptgen prints two whitespace-separated offset/length pairs in bytes.
set -f
# shellcheck disable=SC2086
set -- $layout
[ "$#" -eq 4 ]
[ "$(wc -c < "$BOOTFS")" -le "$2" ]
[ "$(wc -c < "$ROOTFS")" -le "$4" ]

# make_ext4fs may leave inode bitmap padding unset. Repair only a private
# copy, before both the raw and burn images are derived from this layout.
checked=$(mktemp "${OUTPUT}.rootfs.XXXXXX")
trap 'rm -f "$checked"' EXIT
cp "$ROOTFS" "$checked"
rc=0
e2fsck -fp "$checked" || rc=$?
case "$rc" in
    0|1) ;; # clean or safely corrected
    *) echo "Rootfs preen failed (e2fsck status $rc)" >&2; exit "$rc" ;;
esac
e2fsck -fn "$checked"

truncate -s "$(($3 + $4))" "$OUTPUT"
BOOTOFFSET="$(($1 / 512))"
ROOTFSOFFSET="$(($3 / 512))"

dd bs=512 if="$BOOTFS" of="$OUTPUT" seek="$BOOTOFFSET" conv=notrunc
dd bs=512 if="$checked" of="$OUTPUT" seek="$ROOTFSOFFSET" conv=notrunc
