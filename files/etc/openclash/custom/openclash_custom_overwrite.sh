#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
# Called by /etc/init.d/openclash after OpenClash's built-in YAML overwrite.
. /usr/share/openclash/ruby.sh
. /usr/share/openclash/log.sh

LOG_TIP "Start Running Custom Overwrite Scripts..."
CONFIG_FILE="$1"

# ImmortalWrt sysntpd already syncs the system clock via domestic NTP servers.
# Remove the ntp block injected by OpenClash (defaulting to time.apple.com).
ruby_delete "$CONFIG_FILE" "" "ntp"

exit 0
