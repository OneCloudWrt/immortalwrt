# 玩客云 WS1608 · ImmortalWrt + OpenClash

基于 **ImmortalWrt 25.12.2**，内置中文 LuCI、OpenClash 和 ARMv7 版 mihomo 核心，预设 **Redir-Host + 规则模式**，由用户选择配置并启用 OpenClash。

[下载固件](https://github.com/haoqianwei/onecloud-immortalwrt-emmc/releases) · [刷机指南](docs/flashing.md) · [常见问题](docs/flashing.md#恢复与排障) · [自定义构建](docs/building.md)

- **国内分流**。中国大陆 IP 默认直连，GeoIP、GeoSite 和 CHNRoute 数据自动更新。
- **S805 四核调优**。调频、收包和网卡中断分核运行，国内直连下载实测跑满宽带。
- **单网口旁路由**。已配置 LAN 地址伪装，默认关闭 DHCP 和 IPv6 路由通告，由主路由统一分配地址。

## 下载与刷机

已在迅雷玩客云 WS1608（Amlogic S805，8 GB eMMC）上刷入并运行。在 [Releases](https://github.com/haoqianwei/onecloud-immortalwrt-emmc/releases) 的 **Assets** 中选择一个镜像，并下载 `sha256sums.txt`。

| 启动方式 | 下载文件 | 刷写工具 |
|---|---|---|
| 内置 eMMC | `*.burn.img.xz` | [USB Burning Tool（Windows）](docs/flashing.md#windows-线刷) |
| U 盘或 TF 卡（需兼容 U-Boot） | `*.img.gz` | [balenaEtcher](docs/flashing.md#外置介质启动) |

**线刷会覆盖 eMMC 上的系统和引导程序。** 请先备份数据、准备恢复镜像并[校验下载](docs/flashing.md#校验下载)。不要将 `*.img.gz` 直接写入 eMMC。

从外置介质启动后，可按需手动[迁移到 eMMC](docs/flashing.md#迁移到-emmc)。要使用剩余磁盘空间，请按[扩容指南](docs/flashing.md#扩容)操作。

## 首次登录

用网线直连电脑和玩客云。玩客云默认关闭 DHCP，请临时将电脑有线网卡设为 `192.168.1.10`，子网掩码填 `255.255.255.0`。

| 管理页面 | 用户名 | 初始密码 | 主路由网关 |
|---|---|---|---|
| [192.168.1.250](http://192.168.1.250) | `root` | `password` | `192.168.1.1` |

登录后先修改默认密码。管理地址和网关以对应版本的 Release 说明为准。自行构建时可查看 `out/build-info.json`，电脑也要设在相同网段。

<details>
<summary>主路由地址不同，或玩客云的默认地址已被占用？</summary>

在 LuCI 的 **网络 → 接口 → LAN → 编辑** 中，给玩客云选一个与主路由同网段、未占用且在 DHCP 地址池之外的地址，网关填主路由地址。

例如主路由是 `192.168.31.1`，可将玩客云设为 `192.168.31.250`，网关填 `192.168.31.1`。应用后将电脑改为 `192.168.31.10`，访问玩客云的新地址，按页面提示确认。

</details>

## 配置 OpenClash 和客户端

1. 将玩客云接到主路由的 LAN 口。电脑接回家庭网络，恢复自动获取 IP，重新打开玩客云管理页。
2. 进入 **服务 → OpenClash → 配置订阅**，添加兼容 mihomo 的订阅链接，保存并更新。选中要使用的配置，手动启用 OpenClash，在运行状态页确认核心已启动。
3. 在需要分流的设备上打开 IPv4 设置，将**网关和 DNS 都改为玩客云的地址**（默认 `192.168.1.250`）。
4. 用这台设备打开网页，在 OpenClash 的连接页面查看流量。想恢复原来的上网方式，改回设备原先的网络设置即可。

[贡献指南](CONTRIBUTING.md) · [安全反馈](SECURITY.md) · [许可证](LICENSE) · [上游项目及致谢](NOTICE)
