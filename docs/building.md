# 构建与发布

## 本地构建

使用干净的 Ubuntu 24.04 x86_64 工作目录，建议预留足够的编译空间。AmlImg 锁定为 Linux amd64 可执行文件。在仓库根目录执行：

```bash
bash scripts/dependencies.sh
python3 -m unittest discover -s tests -v
bash scripts/check-patches.sh
LAN_IP=192.168.1.250 LAN_GW=192.168.1.1 scripts/build.sh
```

IP 与网关必须是同一 /24 下不同的主机地址。每次构建使用新的工作目录，避免复用旧的 openwrt/ 或 out/。依赖安装需 sudo，编译和封包使用普通用户。

## 配置和输出

基于 ImmortalWrt `v25.12.2` 和 Linux `6.12.103`。安装 kmod 前请核对内核 ABI。

### 软件包与网络

- `config/onecloud.config` 列出固件直接选用的软件包和镜像参数，feeds 安装完成后由 `make defconfig` 补齐依赖（含中文 LuCI、`autocore`、`kmod-tcp-bbr`、OpenClash 及磁盘工具）。官方 `autocore` 的 `/sbin/cpuinfo` 读取 `thermal_zone0`，LuCI 通过 `getCPUInfo` 在“架构”栏显示温度。
- 内置 `dnsmasq-full`、TProxy 和 TUN。单网口 `eth0` 默认关闭 DHCPv4、DHCPv6、RA 和流卸载，上游 DNS 为 `223.5.5.5`、`119.29.29.29`。
- 单网口旁路由默认关闭 IPv4 ICMP Redirect 和 FullCone，启用 LAN 地址伪装、BBR 和 `fq_codel`。Socket 缓冲上限为 7.5 MB。
- `files/etc/uci-defaults/zz-onecloud-openclash` 预置防火墙直转 DNS（`enable_redirect_dns=2`）、绕过服务器地址（`skip_proxy_address=1`）、使用上游规则的域名嗅探与 Geo/CHNRoute 自动更新（默认 Redir-Host，核心架构由上游自动识别，首次有效订阅由 `patches/luci/001-start-first-subscription.patch` 启用服务并复用上游重启逻辑）。

### 调频与收包

- 玩客云使用四核共享的 `schedutil` 调频策略。内核补丁 905 将调频工作线程固定到 CPU0。若 CPU0 不在线或不属于该策略，则保留内核原有分配。
- 网络启动或重载时，`files/usr/libexec/platform/packet-steering.sh` 通过 `ethtool` 仅关闭 `rx-gro-list`。用 `ethtool -k eth0` 可核对默认状态（`generic-receive-offload: on`、`rx-gro-list: off`）。
- 同一脚本按 `eth0` 查找中断号并将中断绑定到 CPU3。RPS 默认使用 CPU1 和 CPU2（掩码 `6`）。RFS 初始流表大小为 4096，将 `steering_flows` 设为 `0` 可单独关闭 RFS。关闭数据包分流会同时关闭 RPS 和 RFS，保留中断绑定。OpenClash 仍可使用全部核心。

### 版本与产物

- `config/versions.env` 记录上游 Tag、commit、内核版本及外部二进制 SHA256。升级时核对下载来源和哈希，检查 feeds 与内核补丁。首次记录的哈希基于实际下载文件。
- `scripts/check-patches.sh` 对照锁定的 ImmortalWrt、其 feeds 指定的 LuCI 和对应 Linux 源码检查补丁。完整编译仍需验证 ImmortalWrt 通用补丁叠加后的结果。
- 封包校验 MBR、FAT32、ext4、启动文件、运维脚本、mihomo 核心及烧录包回读。目标分区为 64 MiB boot 和 512 MiB rootfs，修改布局时同步更新检查与文档。
- `out/` 含压缩镜像、软件清单、完整与差异配置、feeds、版本信息和校验和。构建环境软件包和时间戳仍可能变化，不保证逐字节一致。

## GitHub Actions

在 [构建工作流](https://github.com/haoqianwei/onecloud-immortalwrt-emmc/actions/workflows/build.yml) 中选择 **Run workflow**，按需填写 LAN 地址和网关。

Push 和 PR 只运行 CI。手动构建会将完整的 `out/` 上传为 `firmware` Artifact，包含 `build-info.json` 和构建配置。`sha256sums.txt` 只校验两个压缩镜像。

仅 `main` 分支构建通过校验后自动发布 Release。工作流只上传 `*.burn.img.xz`、`*.img.gz` 和 `sha256sums.txt`。Release 说明公开本次构建的管理地址、网关和组件版本，并提供对应源码、许可证和构建记录的链接。

标签包含工作流运行编号和重试次数，例如 `v25.12.2-r42.1`。本地构建默认使用 `v25.12.2-local`。
