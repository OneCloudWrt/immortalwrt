# 构建与发布

## 本地构建

使用干净的 Ubuntu 24.04 x86_64 工作目录，建议预留足够的编译空间。AmlImg 锁定为 Linux amd64 可执行文件。在仓库根目录执行：

```bash
bash scripts/dependencies.sh
python3 -m unittest discover -s tests -v
bash scripts/check-patches.sh
LAN_IP=192.168.1.250 LAN_GW=192.168.1.1 BUNDLE_CORE=true scripts/build.sh
```

IP 与网关必须是同一 /24 下不同的主机地址。每次构建使用新的工作目录，避免复用旧的 openwrt/ 或 out/。依赖安装需 sudo，编译和封包使用普通用户。

## 配置和输出

- `config/onecloud.config` 为唯一固件配置（含中文 LuCI、`autocore`、`kmod-tcp-bbr`、OpenClash 及磁盘工具）。构建时应用 `patches/immortalwrt/001-autocore-meson8b-tempinfo.patch`，允许 `amlogic/meson8b` 安装官方 `/sbin/tempinfo`，LuCI 通过 `getTempInfo` 显示 `thermal_zone0` 温度。
- 内置旁路由网络调优：`files/etc/sysctl.d/99-onecloud.conf`（关闭单臂 IPv4 ICMP Redirect、BBR + `fq_codel`、7.5 MB Socket 缓冲）、`files/usr/libexec/platform/packet-steering.sh`（将 `eth0` RPS/RFS 分配至 CPU1-3，保留 CPU0 处理 `eth0` IRQ），以及 `99-onecloud-init` 关闭 FullCone 并开启标准 LAN 地址伪装。
- `files/etc/uci-defaults/zz-onecloud-openclash` 与 `openclash_custom_sniffer.yaml` 预置 ARMv7 Meta 核心参数、防火墙直转 DNS（`enable_redirect_dns=2`）、Meta Sniffer 与 Geo/CHNRoute 自动更新（默认保持未启用，导入订阅后直接启动）。
- `config/versions.env` 记录上游 Tag、commit、内核版本、修订号及外部二进制 SHA256。升级时核对下载来源和哈希，检查 feeds 与内核补丁。首次记录的哈希基于实际下载文件。
- `scripts/check-patches.sh` 在 Linux 对应版本的原始文件上检查补丁。完整编译仍需验证 ImmortalWrt 通用补丁叠加后的结果。
- 封包校验 MBR、FAT32、ext4、启动文件、运维脚本、可选核心及烧录包回读。目标分区为 64 MiB boot 和 512 MiB rootfs，修改布局时同步更新检查与文档。
- `out/` 含压缩镜像、软件清单、完整与差异配置、feeds、版本信息和校验和。构建环境软件包和时间戳仍可能变化，不保证逐字节一致。

## GitHub Actions

Push 和 PR 运行 CI。手动构建上传 firmware Artifact。仅在 main 分支勾选 **Create a draft firmware release (main only)** 后，draft job 获得写权限并生成草稿。标签格式为 `v25.12.2-r1`。同一版本变更配置或重新发布时递增 REVISION。

发布前下载并验证本次产物，补充[实测记录](compatibility.md)、已知问题、更新日志、源码和第三方许可证材料。检查草稿中的版本、LAN 地址和核心选项，再由维护者手动发布。自定义 LAN 设置会出现在产物中。
