#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
# CPU0 runs the schedutil worker, CPUs 1-2 handle RPS, CPU3 handles eth0 IRQ.
mode="${1:-1}"
rxq="/sys/class/net/eth0/queues/rx-0"
[ -d "$rxq" ] || exit 0

# Keep ordinary GRO. GRO fraglists reduced download throughput on this board.
ethtool -K eth0 rx-gro-list off || logger -t packet-steering "Cannot disable rx-gro-list on eth0"

# The IRQ number can change across boots. Keep its affinity independent of RPS.
irq=$(awk '$1 ~ /^[0-9]+:$/ && $NF == "eth0" { sub(/:$/, "", $1); print $1; exit }' /proc/interrupts)
affinity="/proc/irq/$irq/smp_affinity_list"
if [ -n "$irq" ] && [ -w "$affinity" ]; then
	echo 3 > "$affinity" || logger -t packet-steering "Cannot bind eth0 IRQ $irq to CPU3"
fi

if [ "$mode" = "0" ]; then
	[ -w "$rxq/rps_cpus" ] && echo 0 > "$rxq/rps_cpus"
	[ -w "$rxq/rps_flow_cnt" ] && echo 0 > "$rxq/rps_flow_cnt"
	exit 0
fi

flows=$(uci -q get 'network.@globals[0].steering_flows')
case "$flows" in
	''|*[!0-9]*) flows=0 ;;
esac
[ -w "$rxq/rps_cpus" ] && echo 6 > "$rxq/rps_cpus"
[ -w "$rxq/rps_flow_cnt" ] && echo "$flows" > "$rxq/rps_flow_cnt"
exit 0
