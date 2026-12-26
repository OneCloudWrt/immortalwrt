# 使用 ImageBuilder 打包固件

本项目只运行玩客云专用 ImageBuilder。工具包缺失、校验失败或软件包不兼容时，构建会停止，不会转入源码编译。

## 快速开始

仓库已锁定 [momo 分支的 ImageBuilder 构建](https://github.com/OneCloudWrt/imagebuilder/actions/runs/51934361228)，随包提供 `kmod-dummy` 和 `kmod-netlink-diag`。在本项目的 Actions 中选择 `momo` 分支，运行 **Build OneCloud ImmortalWrt eMMC Firmware**，填写管理地址和网关。两者必须是同一 /24 下不同的主机地址。**在 main 分支运行会自动公开发布固件。**

分支工具包使用 `IB_TAG=run-<运行编号>`，本地需要安装 GitHub CLI 并用 `gh auth login` 登录。本次 Artifact 于 2027-03-26 到期。可用 `IB_ARCHIVE=/path/to/imagebuilder.tar.zst` 指定本地副本，脚本仍校验 SHA256。过期且没有副本时需重新构建并更新编号和 SHA256。切换至正式版时，从[同一份 Release](https://github.com/OneCloudWrt/imagebuilder/releases) 取标签和 `sha256sums.txt` 中 `imagebuilder.tar.zst` 的 SHA256，更新 `config/versions.env` 的 `IB_TAG` 和 `IB_SHA256`。构建从工具包内的 `versions.env` 读取上游版本、提交和内核版本。

## 日常更新

| 要修改的内容 | 操作 |
|---|---|
| 网络参数、首次启动和运维脚本 | 修改 `files/` 下的对应文件 |
| 添加或移除可用的软件包 | 编辑 `config/onecloud.config`，每行写一个包名。排除默认包时在名称前加减号，例如 `-dnsmasq` |
| Momo | 更新 `MOMO_TAG` 和对应 OpenWrt 版本、`arm_cortex-a5_vfpv4` 发布压缩包的 `MOMO_SHA256` |
| sing-box | 更新 `SING_BOX_VERSION` 和官方 Linux ARMv7 musl 压缩包的 `SING_BOX_SHA256` |
| 内核、设备树、分区布局或缺少的依赖 | 在 ImageBuilder 项目更新并重新发布工具包，再更新本项目的版本和校验值 |

不要混用不同内核 ABI 的 kmod。工具包只携带官方缺少的板级软件包，包括内核、驱动、部分运行库和 `autocore`。LuCI、中文语言包、`dnsmasq-full` 和普通软件从对应版本的 ImmortalWrt 官方 ARM 软件源联网安装。在线软件版本可能变化，以构建产物中的 `manifest.txt` 为准。

构建脚本校验 [Momo 发布包](https://github.com/nikkinikki-org/OpenWrt-momo/releases) 的 SHA256，按包内索引选择服务、LuCI 和简体中文 APK，使用临时密钥签名后通过文件路径交给 ImageBuilder。脚本将校验后的 [sing-box 官方核心](https://github.com/SagerNet/sing-box/releases) 和许可证封装成同名 APK，由 Momo 直接启动。封包时比对镜像中的核心文件，用 QEMU 检查 ARM 版本、Naive 出站和 Clash API。

## 本地打包

使用 Ubuntu 24.04 x86_64。仅安装依赖需要 sudo。在仓库根目录运行以下命令。

```bash
bash scripts/dependencies.sh
python3 -m unittest discover -s tests -v
LAN_IP=192.168.1.250 LAN_GW=192.168.1.1 scripts/build.sh
```

只想验证选包时，安装依赖后运行 `scripts/build.sh --check-packages`。它会联网执行 `make manifest`，在临时目录安装软件并核对关键包、内核和 Momo、sing-box 版本，不生成镜像或改动 `out/`。

每次构建都在独立临时目录解压工具包。再次打包前请移走之前的 `out/`。

## 配置和输出

ImmortalWrt 和 Linux 版本由所选 ImageBuilder 决定。安装 kmod 前请核对内核 ABI。

### 软件包与网络

- 官方 `autocore` 的 `/sbin/cpuinfo` 读取 `thermal_zone0`，LuCI 通过 `getCPUInfo` 在“架构”栏显示温度。
- 内置 `dnsmasq-full`、TProxy 和 TUN。单网口 `eth0` 默认关闭 DHCPv4 和 DHCPv6 服务、RA、流卸载和 `odhcpd` 服务，清理未使用的 ULA 前缀，上游 DNS 为 `223.5.5.5`、`119.29.29.29`。
- `lan6` 通过 `@lan` 获取 IPv6 地址和默认路由，不请求下游前缀，不采用上游 DNS。LAN 侧 IPv6 入站仅允许必要的 DHCPv6、ICMPv6 和已建立连接的返回流量。管理请使用 IPv4。
- 单网口旁路由默认关闭 IPv4 ICMP Redirect 和 FullCone，启用 LAN 地址伪装、BBR、`fq_codel` 和 TCP MTU 探测（`tcp_mtu_probing=1`），已建立 TCP 连接跟踪超时设为 3600 秒，Socket 缓冲上限为 7.5 MB，RFS 全局表与单队列流表统一为 4096。
- `files/etc/uci-defaults/zz-onecloud-momo` 由 Momo 管理核心，文件描述符软硬限制均为 65535。仅接管 LAN 客户端的 IPv4 DNS、TCP 和 UDP，默认绕过中国大陆 IPv4 地址。本机直连，系统统一对时。保留配置升级时跳过初始化。

### 调频与收包

- 玩客云使用四核共享的 `schedutil` 调频策略。内核补丁 905 将调频工作线程固定到 CPU0。若 CPU0 不在线或不属于该策略，则保留内核原有分配。
- 网络启动或重载时，`files/usr/libexec/platform/packet-steering.sh` 通过 `ethtool` 仅关闭 `rx-gro-list`。用 `ethtool -k eth0` 可核对默认状态（`generic-receive-offload: on`、`rx-gro-list: off`）。
- 同一脚本按 `eth0` 查找中断号并将中断绑定到 CPU3。RPS 默认使用 CPU1 和 CPU2（掩码 `6`）。RFS 初始流表大小为 4096，将 `steering_flows` 设为 `0` 可单独关闭 RFS。关闭数据包分流会同时关闭 RPS 和 RFS，保留中断绑定。

### 版本与产物

- 封包校验 MBR、FAT32、ext4、启动文件、运维脚本及烧录包回读。目标分区为 64 MiB boot 和 128 MiB rootfs，修改布局时同步更新检查与文档。
- `out/` 含压缩镜像、实际安装清单、工具包配置、选包清单、版本信息和校验和。构建环境软件包和时间戳仍可能变化，不保证逐字节一致。

## GitHub Actions

每次 Push 和 PR 都运行静态检查和单元测试。只有改动 `config/onecloud.config`、`config/versions.env`、`scripts/build.sh` 或 `.github/workflows/packages.yml` 时，才额外运行 **Check ImageBuilder packages** 联网验证选包。

手动构建会将完整的 `out/` 上传为 `firmware` Artifact，包含 `build-info.json` 和构建配置。`sha256sums.txt` 校验线刷镜像、外置镜像和 LuCI 升级包。

仅 `main` 分支构建通过校验后自动发布 Release。工作流只上传 `*.burn.img.xz`、`*.img.gz`、`*.sysupgrade.tar` 和 `sha256sums.txt`。Release 说明公开本次构建的管理地址、网关和组件版本，并提供对应源码、许可证和构建记录的链接。

标签包含工作流运行编号和重试次数，例如 `v25.12.2-r42.1`。本地构建默认使用 `v25.12.2-local`。
