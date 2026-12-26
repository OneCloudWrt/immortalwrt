# 玩客云 WS1608 · ImmortalWrt + Momo

基于 **ImmortalWrt 25.12.2**，内置中文 LuCI、[Momo](https://github.com/nikkinikki-org/OpenWrt-momo) 和支持 Naive 出站的官方 ARMv7 musl 版 sing-box。默认关闭代理，导入配置后可为指定客户端分流。

[刷机指南](docs/flashing.md) · [常见问题](docs/flashing.md#恢复与排障) · [自定义构建](docs/building.md)

- **IPv4 透明代理**。TCP 使用 Redirect，UDP 使用 TPROXY。保留地址和中国大陆 IPv4 地址默认直连，普通 DNS 请求仍由 Momo 接管。
- **S805 四核调优**。调频、收包和网卡中断分核运行。
- **单网口旁路由**。支持原生 IPv6 出站和 IPv6 代理节点。默认启用 LAN 地址伪装，关闭 DHCP 服务和 IPv6 路由通告，由主路由统一分配地址。

自定义固件统一使用[玩客云专用 ImageBuilder](https://github.com/OneCloudWrt/imagebuilder)。更新软件和配置请看[打包指南](docs/building.md)。

## 下载与刷机

本分支面向迅雷玩客云 WS1608，尚未实机验证。请从 `momo` 分支的 [Actions 构建](https://github.com/OneCloudWrt/immortalwrt/actions/workflows/build.yml) 下载 `firmware`，解压后选择镜像和同包的 `sha256sums.txt`。从其他代理方案切换时，先备份，再进行不保留配置的升级，以应用新默认值。

| 启动方式 | 下载文件 | 刷写工具 |
|---|---|---|
| 已支持原生升级的 eMMC 系统 | `*.sysupgrade.tar` | [LuCI 备份与升级](docs/online-upgrade.md) |
| 内置 eMMC | `*.burn.img.xz` | [USB Burning Tool（Windows）](docs/flashing.md#windows-线刷) |
| U 盘或 TF 卡（需兼容 U-Boot） | `*.img.gz` | [balenaEtcher](docs/flashing.md#外置介质启动) |

**线刷会覆盖 eMMC 上的系统和引导程序。** 请先备份数据、准备恢复镜像并[校验下载](docs/flashing.md#校验下载)。不要将 `*.img.gz` 直接写入 eMMC。

外置系统可[迁移到 eMMC](docs/flashing.md#迁移到-emmc)。根文件系统初始大小为 128 MiB。首次线刷或外置启动后，请先[扩容](docs/flashing.md#扩容)，再启动 Momo。

旧版固件缺少升级入口时，先按[首次接入说明](docs/online-upgrade.md)安装平台脚本。原生升级尚待实机刷写验证。

## 首次登录

用网线直连电脑和玩客云。玩客云默认关闭 DHCP，请临时将电脑有线网卡设为 `192.168.1.10`，子网掩码填 `255.255.255.0`。

| 管理页面 | 用户名 | 初始密码 | 主路由网关 |
|---|---|---|---|
| [192.168.1.250](http://192.168.1.250) | `root` | `password` | `192.168.1.1` |

登录后先修改默认密码。自定义地址和网关见 Release 说明或 `out/build-info.json`。

<details>
<summary>主路由地址不同，或玩客云的默认地址已被占用？</summary>

在 LuCI 的 **网络 → 接口 → LAN → 编辑** 中，给玩客云选一个与主路由同网段、未占用且在 DHCP 地址池之外的地址，网关填主路由地址。

例如主路由是 `192.168.31.1`，可将玩客云设为 `192.168.31.250`，网关填 `192.168.31.1`。应用后将电脑改为 `192.168.31.10`，访问玩客云的新地址，按页面提示确认。

</details>

## 配置 Momo 和客户端

1. 将玩客云接入主路由 LAN 口，电脑恢复自动获取 IP。先完成[扩容](docs/flashing.md#扩容)并确认系统时间和 DNS 正常。
2. 打开 **服务 → Momo**，导入可信的完整 sing-box JSON 配置或对应订阅，选择该配置。仅有节点列表不能直接启动透明代理。无需另行启动 sing-box 服务。
3. 核对下表中的入站标签、类型和端口，确保 DNS 入站有对应的 `hijack-dns` 路由规则。由 Momo 管理防火墙和策略路由，避免同时启用 TUN 自动路由。
4. 启用 Momo，检查日志和运行状态。将一台测试设备的 **IPv4 网关和 DNS** 都设为玩客云（默认 `192.168.1.250`），验证域名解析、局域网访问和代理出口后再调整其他设备。

| 入站标签 | 类型 | 用途 |
|---|---|---|
| `redirect-in` | `redirect` | TCP |
| `tproxy-in` | `tproxy` | UDP |
| `dns-in` | `direct` | TCP/UDP 53 的 DNS 请求 |

三个入站都需设置互不冲突的 `listen_port`，并能接收 IPv4 流量。详见 [Momo 使用说明](https://github.com/nikkinikki-org/OpenWrt-momo/wiki)。

Momo 使用随包附带的中国大陆 IPv4 地址表。命中绕过规则的连接不会进入 sing-box，也不会显示在其连接面板中。如果需要通过代理访问使用大陆 CDN 的域名，请在 Momo 中关闭大陆 IPv4 绕过。

玩客云本机直连。主路由通告的 IPv6 默认路由可能让客户端绕过旁路由，需要全程分流时请在这些客户端关闭 IPv6。加密 DNS 也不受 53 端口劫持控制。停用 Momo 后客户端仍可能直连，恢复原网络时将网关和 DNS 改回自动获取。

[贡献指南](CONTRIBUTING.md) · [安全反馈](SECURITY.md) · [许可证](LICENSE) · [上游项目及致谢](NOTICE)
