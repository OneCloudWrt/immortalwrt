# OneCloud ImmortalWrt

迅雷玩客云 WS1608（Amlogic S805，8 GB eMMC）专用的 ImmortalWrt 固件构建项目。预装中文 LuCI、OpenClash、单网口旁路由优化及手动磁盘工具。

[构建固件](../../actions/workflows/build.yml) · [查看发布](../../releases) · [刷机指南](docs/flashing.md) · [恢复与排障](docs/recovery.md) · [验证记录](docs/compatibility.md)

> [!WARNING]
> **实验阶段，各版本的构建和实机验证情况见[验证记录](docs/compatibility.md)。** 线刷、安装和重新分区可能清空 eMMC。先备份数据并准备恢复方案。首次启动请使用隔离网络，root 默认密码为 `password`，登录后及时修改密码。

## 特性一览

- 基于 ImmortalWrt `v25.12.2` 和 Linux `6.12.103`（`arm_cortex-a5_vfpv4`），含 OneCloud 设备树、内核补丁、`autocore` 温度显示和 `schedutil` 默认调频。
- 预装中文 LuCI、OpenClash（含 `dnsmasq-full`、TProxy、TUN，内置 `mihomo` ARMv7 核心）及手动 eMMC 安装/扩容工具。
- 内置单臂旁路由调优：TCP BBR + `fq_codel`、7.5 MB Socket 缓冲、关闭 ICMP Redirect、`eth0` RPS/RFS 分流至 CPU1-3。
- 安装 kmod 前请核对内核 ABI，避免强制安装不匹配的软件包。

## 获取固件

在自己的 Fork 开启 Actions，选择 **Build OneCloud ImmortalWrt eMMC Firmware → Run workflow**，设置 LAN 地址和网关。main 分支构建成功并通过校验后自动发布到 [Releases](../../releases)，也可以下载 **firmware** Artifact。

| 使用场景 | 文件 |
|---|---|
| Windows USB Burning Tool 线刷 eMMC | `*.burn.img.xz` |
| 已有兼容 U-Boot，从 U 盘或 TF 卡启动 | `*.img.gz` |
| 核对文件及来源 | `sha256sums.txt`、`build-info.json`、`manifest.txt` |
| 检查构建配置 | `config.txt`、`diffconfig.txt`、`feeds.txt`、`versions.env` |

**先校验压缩文件，再解压和刷写。** 裸盘镜像不含线刷底包，不能用来直接覆盖内置 eMMC。详见[刷机指南](docs/flashing.md)。

## 初次登录

| 设置 | 默认值 |
|---|---|
| 管理地址 | http://192.168.1.250 |
| 账号 / 密码 | `root` / `password`（首次登录后建议修改） |
| 网关 | `192.168.1.1` |
| DNS | `223.5.5.5`、`119.29.29.29`（避免与主路由 DNS 形成环路） |
| LAN | `eth0`（移除未用 `br-lan`），静态 IPv4，子网掩码 `255.255.255.0` |
| DHCPv4、DHCPv6、RA、流卸载、FullCone | 关闭 |
| 旁路由网络优化 | BBR + `fq_codel`、7.5 MB Socket 缓冲、关闭 ICMP Redirect、`eth0` RPS/RFS（CPU1-3）及 LAN 地址伪装 |

自定义地址以 `build-info.json` 为准。直连时可将电脑临时设为同网段未占用地址，如 `192.168.1.10/24`。

在 LuCI 的 **服务 → OpenClash → 配置订阅** 添加兼容 Mihomo 的订阅链接，保存并更新订阅。首次成功下载有效配置后自动启用 OpenClash，默认使用 **Redir-Host** 和规则模式。

## 手动维护

本项目不会在首次启动时自动扩容或迁移系统。以下两个命令只做安装预检或导出引导区。

```sh
install-to-emmc --check
install-to-emmc --backup
```

备份只包含开头 4 MiB，保存在临时内存中，重启前务必复制到其他设备。完整安装及扩容操作见[刷机指南](docs/flashing.md)。

## 开发与反馈

- [构建、依赖和发布](docs/building.md) · [更新记录](CHANGELOG.md)
- [贡献指南](CONTRIBUTING.md) · [安全反馈](SECURITY.md)
- [许可证](LICENSE) · [上游项目及致谢](NOTICE)
