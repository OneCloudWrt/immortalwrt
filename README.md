# 玩客云 WS1608 · ImmortalWrt + OpenClash

基于 **ImmortalWrt 25.12.2**，内置中文 LuCI 和 OpenClash，预设 **Redir-Host + 规则模式**。

[下载固件](https://github.com/OneCloudWrt/immortalwrt/releases) · [刷机指南](docs/flashing.md) · [常见问题](docs/flashing.md#恢复与排障) · [自定义构建](docs/building.md)

- **国内分流**。中国大陆 IP 默认直连，GeoIP、GeoSite 和 CHNRoute 数据自动更新。
- **S805 四核调优**。调频、收包和网卡中断分核运行，国内直连下载实测跑满宽带。
- **单网口旁路由**。支持原生 IPv6 出站和 IPv6 代理节点。默认启用 LAN 地址伪装，关闭 DHCP 服务和 IPv6 路由通告，由主路由统一分配地址。

自定义固件统一使用[玩客云专用 ImageBuilder](https://github.com/OneCloudWrt/imagebuilder)。更新软件和配置请看[打包指南](docs/building.md)。

## 下载与刷机

已在迅雷玩客云 WS1608（Amlogic S805，8 GB eMMC）上刷入并运行。在 [Releases](https://github.com/OneCloudWrt/immortalwrt/releases) 的 **Assets** 中选择一个镜像，并下载 `sha256sums.txt`。

| 启动方式 | 下载文件 | 刷写工具 |
|---|---|---|
| 已支持原生升级的 eMMC 系统 | `*.sysupgrade.tar` | [LuCI 备份与升级](docs/online-upgrade.md) |
| 内置 eMMC | `*.burn.img.xz` | [USB Burning Tool（Windows）](docs/flashing.md#windows-线刷) |
| U 盘或 TF 卡（需兼容 U-Boot） | `*.img.gz` | [balenaEtcher](docs/flashing.md#外置介质启动) |

**线刷会覆盖 eMMC 上的系统和引导程序。** 请先备份数据、准备恢复镜像并[校验下载](docs/flashing.md#校验下载)。不要将 `*.img.gz` 直接写入 eMMC。

外置系统可[迁移到 eMMC](docs/flashing.md#迁移到-emmc)。根文件系统初始大小为 128 MiB。首次线刷或外置启动后，请先[扩容](docs/flashing.md#扩容)，再启动 OpenClash。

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

## 配置 OpenClash 和客户端

将玩客云接入主路由的 LAN 口，电脑恢复自动获取 IP。固件不预装 mihomo。首次启动 OpenClash 时若缺少核心，插件会尝试联网下载。若下载失败，可[手动更新核心](#更新-mihomo)。

订阅入口在 **服务 → OpenClash → 配置订阅**。

需要分流的设备将 **IPv4 网关和 DNS** 都设为玩客云的地址（默认 `192.168.1.250`）。使用 IPv6 代理节点时，请保留主路由 LAN 侧 IPv6。OpenClash 默认不向客户端返回 AAAA 记录，但终端仍可从主路由获取 IPv6 地址。若要避免终端经主路由直连 IPv6，可在分流设备上关闭 IPv6。可在 OpenClash 的连接页面核对该设备的流量。

### 更新 mihomo

如需指定稳定版，先确认已[扩容](docs/flashing.md#扩容)，再下载 [mihomo v1.19.36（Linux ARMv7）](https://github.com/MetaCubeX/mihomo/releases/download/v1.19.36/mihomo-linux-armv7-v1.19.36.gz)。若已有更新版本，无需降级。

在电脑上核对压缩包的 SHA256，确认与下方一致后，在 **OpenClash → 配置管理** 中选择 Meta 核心并上传 `.gz` 文件。重启 OpenClash 后检查运行中的核心版本。

```text
e280af3d2ddec6b0d9d41d11c3369cd5e12104668750c1f044ec62375192df6c
```

[贡献指南](CONTRIBUTING.md) · [安全反馈](SECURITY.md) · [许可证](LICENSE) · [上游项目及致谢](NOTICE)
