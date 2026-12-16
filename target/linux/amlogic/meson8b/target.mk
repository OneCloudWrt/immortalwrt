# SPDX-License-Identifier: GPL-2.0-only

ARCH:=arm
SUBTARGET:=meson8b
BOARDNAME:=Amlogic S805 boards (32 bit)
CPU_TYPE:=cortex-a5
CPU_SUBTYPE:=vfpv4
KERNEL_PATCHVER:=6.12

define Target/Description
	Amlogic S805 (32-bit ARM Cortex-A5, arm_cortex-a5_vfpv4) bare-metal eMMC target.
	Matches official ImmortalWrt 25.12 arm_cortex-a5_vfpv4 apk feeds.
endef
