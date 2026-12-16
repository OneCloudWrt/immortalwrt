# SPDX-License-Identifier: GPL-2.0-only
#
# Copyright (C) 2006-2024 OpenWrt.org

include $(TOPDIR)/rules.mk

ARCH:=arm
BOARD:=amlogic
BOARDNAME:=Amlogic Meson family
FEATURES:=boot-part ext4 fpu legacy-sdcard squashfs usbgadget
SUBTARGETS:=meson8b

KERNEL_PATCHVER:=6.12

define Target/Description
	Build dedicated eMMC firmware images for Amlogic Meson8b (OneCloud WS1608).
endef

include $(INCLUDE_DIR)/target.mk

DEFAULT_PACKAGES += \
	e2fsprogs \
	resize2fs

KERNELNAME:=Image dtbs

$(eval $(call BuildTarget))
