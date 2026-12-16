#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
# Keep CPU0 dedicated to eth0 IRQ + NAPI; steer RPS/RFS to CPU1-3 (mask e).
mode="${1:-1}"
rxq="/sys/class/net/eth0/queues/rx-0"
[ -d "$rxq" ] || exit 0

if [ "$mode" = "0" ]; then
	[ -w "$rxq/rps_cpus" ] && echo 0 > "$rxq/rps_cpus"
	[ -w "$rxq/rps_flow_cnt" ] && echo 0 > "$rxq/rps_flow_cnt"
	exit 0
fi

flows="$(uci -q get network.@globals[0].steering_flows 2>/dev/null || true)"
case "$flows" in
	''|*[!0-9]*|0) flows=4096 ;;
esac
[ -w "$rxq/rps_cpus" ] && echo e > "$rxq/rps_cpus"
[ -w "$rxq/rps_flow_cnt" ] && echo "$flows" > "$rxq/rps_flow_cnt"
exit 0
