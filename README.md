# 玩客云 OneCloud · ImmortalWrt + OpenClash

适用于 **迅雷玩客云 WS1608**（Amlogic S805，8 GB eMMC）。用一根网线接入主路由，让指定设备通过玩客云上网。主路由继续负责拨号和分配 IP。

固件内置中文 LuCI、OpenClash 和 mihomo 核心，默认使用 **Redir-Host + 规则模式**。准备好兼容 mihomo 的订阅链接即可。

[下载固件](https://github.com/haoqianwei/onecloud-immortalwrt-emmc/releases) · [刷机指南](https://github.com/haoqianwei/onecloud-immortalwrt-emmc/blob/main/docs/flashing.md) · [常见问题](https://github.com/haoqianwei/onecloud-immortalwrt-emmc/blob/main/docs/recovery.md) · [自定义构建](https://github.com/haoqianwei/onecloud-immortalwrt-emmc/blob/main/docs/building.md)

> [!WARNING]
> 固件仍处于实验阶段，请先查看[验证记录](https://github.com/haoqianwei/onecloud-immortalwrt-emmc/blob/main/docs/compatibility.md)。线刷会覆盖 eMMC 上的系统和引导程序。刷机前请备份数据并准备恢复方案。

## 1. 选择固件

打开 [Releases](https://github.com/haoqianwei/onecloud-immortalwrt-emmc/releases)，在 **Assets** 中按启动方式下载一个镜像，同时下载 `sha256sums.txt` 和 `build-info.json`。如果还没有发布版本，可[自行构建](https://github.com/haoqianwei/onecloud-immortalwrt-emmc/blob/main/docs/building.md#github-actions)。

| 你想怎么用 | 下载文件 | 下一步 |
|---|---|---|
| 用 Windows 直接刷入内置 eMMC | `*.burn.img.xz` | 解压后用 [USB Burning Tool 线刷](https://github.com/haoqianwei/onecloud-immortalwrt-emmc/blob/main/docs/flashing.md#windows-线刷) |
| 已有兼容 U-Boot，想先从 U 盘或 TF 卡体验 | `*.img.gz` | 用 [balenaEtcher 写入外置介质](https://github.com/haoqianwei/onecloud-immortalwrt-emmc/blob/main/docs/flashing.md#外置介质启动) |

刷写前先[校验压缩文件](https://github.com/haoqianwei/onecloud-immortalwrt-emmc/blob/main/docs/flashing.md#校验下载)。**不要将 `*.img.gz` 直接写入内置 eMMC**，它不含线刷所需的引导底包。

## 2. 登录玩客云

下表是默认设置。下载的固件可能使用自定义地址，请先核对 `build-info.json` 中的 `lan_ip` 和 `gateway`。

| 项目 | 默认值 |
|---|---|
| 管理页面 | [http://192.168.1.250](http://192.168.1.250) |
| 用户名 / 密码 | `root` / `password` |
| 主路由网关 | `192.168.1.1` |
| 子网掩码 | `255.255.255.0` |

首次登录建议用网线直连电脑。玩客云默认关闭 DHCP，请临时把电脑的有线网卡设为 `192.168.1.10`，子网掩码填 `255.255.255.0`。登录后建议修改公开的默认密码。

**主路由是 `192.168.31.1` 怎么办？** 在 LuCI 的 **网络 → 接口 → LAN → 编辑** 中，把玩客云地址改为未占用的 `192.168.31.250`，网关改为 `192.168.31.1`。应用后切换到新网段并访问新地址，按页面提示确认。也可以在[构建时指定地址](https://github.com/haoqianwei/onecloud-immortalwrt-emmc/blob/main/docs/building.md#github-actions)。

## 3. 添加订阅

1. 将玩客云接到主路由的 LAN 口，电脑恢复自动获取 IP，重新打开玩客云管理页。
2. 进入 **服务 → OpenClash → 配置订阅**，添加订阅链接，保存并更新。
3. 打开 OpenClash 运行状态页，确认核心正在运行，模式为 **Redir-Host**。首次有效订阅更新后应自动启用。若未启动，请先确认已选中下载的配置，再[检查日志](https://github.com/haoqianwei/onecloud-immortalwrt-emmc/blob/main/docs/recovery.md)。

## 4. 让指定设备使用旁路由

添加订阅不会自动改变家中其他设备的上网路径。建议先选一台设备，在它的 IPv4 设置中保留原有地址和子网掩码，把**网关和 DNS 都指向玩客云**。

| 主路由地址 | 设备的网关和 DNS |
|---|---|
| `192.168.1.1` | `192.168.1.250` |
| `192.168.31.1` | `192.168.31.250`（假设已按上例修改） |

用这台设备打开网页，在 OpenClash 连接页面查看流量。想恢复原来的上网方式时，将设备改回原先的网络设置即可。

## 系统与维护

- 基于 ImmortalWrt `v25.12.2` 和 Linux `6.12.103`，使用 `schedutil` 调频。官方 `autocore` 在 LuCI 概览的“架构”栏显示温度。安装 kmod 前请核对内核 ABI。
- 默认将 `schedutil` 调频线程绑定到 CPU0，由 CPU1 和 CPU2 分担 RPS 收包处理，CPU3 处理 `eth0` 网卡中断，减少调频与网卡中断对同一核心的争用。
- 默认保留普通 GRO，仅关闭 `eth0` 的 `rx-gro-list`。国内直连下载的实测结果见[兼容性记录](docs/compatibility.md)。
- 单网口 `eth0`，关闭 DHCPv4、DHCPv6、RA、流卸载和 FullCone，启用 LAN 地址伪装。上游 DNS 为 `223.5.5.5`、`119.29.29.29`。
- 内置 `dnsmasq-full`、TProxy、TUN、BBR 和 RPS/RFS。详细参数见[构建指南](https://github.com/haoqianwei/onecloud-immortalwrt-emmc/blob/main/docs/building.md#配置和输出)。
- 首次启动不会自动迁移或扩容。按需查看[迁移到 eMMC](https://github.com/haoqianwei/onecloud-immortalwrt-emmc/blob/main/docs/flashing.md#迁移到-emmc)或[扩容](https://github.com/haoqianwei/onecloud-immortalwrt-emmc/blob/main/docs/flashing.md#扩容)。

## 开发与反馈

[构建固件](https://github.com/haoqianwei/onecloud-immortalwrt-emmc/actions/workflows/build.yml) · [更新记录](https://github.com/haoqianwei/onecloud-immortalwrt-emmc/blob/main/CHANGELOG.md) · [贡献指南](https://github.com/haoqianwei/onecloud-immortalwrt-emmc/blob/main/CONTRIBUTING.md) · [安全反馈](https://github.com/haoqianwei/onecloud-immortalwrt-emmc/blob/main/SECURITY.md) · [许可证](https://github.com/haoqianwei/onecloud-immortalwrt-emmc/blob/main/LICENSE) · [上游项目及致谢](https://github.com/haoqianwei/onecloud-immortalwrt-emmc/blob/main/NOTICE)
