# 刷机与迁移

仅面向玩客云 WS1608。确认板型、备份配置和个人数据，保存已知可用的恢复镜像。刷写期间请保持供电稳定。首次尝试建议在已有兼容引导的设备上先用外置介质验证。

## 校验下载

解压 Artifact 的 ZIP 后，在包含全部产物的目录运行以下任一命令。

```sh
sha256sum -c sha256sums.txt       # Linux
shasum -a 256 -c sha256sums.txt   # macOS
```

仅下载单个固件时，Windows PowerShell 可运行 `Get-FileHash .\*.img.xz -Algorithm SHA256` 或 `Get-FileHash .\*.img.gz -Algorithm SHA256`，逐字比较对应行。校验不符立即停止。校验和用于检查文件一致性，下载来源也需要可信。

## 外置介质启动

1. 确认已装支持 USB 或 TF 引导的 [hzyitc U-Boot](https://github.com/hzyitc/u-boot)。原厂环境请先确认启动方式。
2. 用 balenaEtcher 将 `*.img.gz` 写入可清空的 U 盘或 TF 卡。核对盘符和容量，写入会覆盖所选介质。
3. 断电后只插入这一块外置存储，再通电。当前 USB 启动参数使用 `/dev/sda2`，多盘可能改变枚举顺序。
4. 登录后检查 `cat /proc/cmdline`、`df -h /`、`lsblk` 和网络。确认系统来自外置介质。

## 迁移到 eMMC

迁移会格式化目标 boot 和 rootfs，复制当前系统及密码、订阅等敏感配置。停止高频写入服务，避免复制期间文件变化。在线复制无法保证快照一致性。

脚本支持直接复用两种分区布局。两者的 boot 都是 256 MiB，rootfs 紧随其后。用 `parted -s /dev/mmcblk1 unit s print` 核对 512 字节扇区的起始位置。

| 布局 | boot 起始扇区 | rootfs 起始扇区 |
|---|---:|---:|
| hzyitc build-20221028-0940 | 32768（16 MiB） | 557056（272 MiB） |
| 旧版安装脚本重建的布局 | 221184（108 MiB） | 745472（364 MiB） |

匹配时无需 `--repartition`。复用分区表仍会格式化两个分区。旧版脚本只识别第二种布局，遇到第一种请更新安装脚本。

1. 运行 `install-to-emmc --check` 或 `--dry-run`，核对目标 CID、容量和布局。目标必须是 8 GB 内置 MMC，且未挂载、未用作交换分区。
2. 运行 `install-to-emmc --backup`，把输出路径中的文件复制到电脑。它只保存前 4 MiB，不能恢复整个系统。
3. 对符合布局的目标，运行 `install-to-emmc`，确认计划后输入 `yes`。现有分区会被复用，容量取决于原始布局。
4. 仅在确认需要重建 MBR 时，先执行 `install-to-emmc --check --repartition`。确认后再执行 `install-to-emmc --repartition`。此操作尝试保留引导代码，重建 108–364 MiB 的 boot 和剩余空间的 rootfs。额外分区会导致脚本拒绝执行。不要用 `--yes` 绕过人工核对。
5. 成功后执行 `poweroff`，断电拔出外置介质，再启动验证。失败时保留外置启动盘和日志，参见[恢复指南](recovery.md)。

## Windows 线刷

1. 解压 `*.burn.img.xz`，用 Amlogic USB Burning Tool 导入 `*.burn.img`。
2. 确认接受清空 eMMC 及覆盖引导程序后，按所用底包要求选择普通擦除 flash 和擦除 bootloader。点击开始。
3. 设备断电，使用靠近 HDMI 的 USB 口连接电脑，按对应板型的烧录模式要求接入。已刷兼容 U-Boot 的设备可尝试直接通电进入 USB Burn。不同主板触点可能不同，无法确认时停止操作。
4. 等待工具明确提示成功，点击停止，断开 USB 和电源，再接网线通电。请在隔离网络完成首次登录。

## 扩容

先备份，确认当前根分区为本项目 ext4 第二分区。执行 `expand-rootfs` 会尝试把当前根分区扩展至盘尾，再在线扩展 ext4。用 `df -h /` 和 `lsblk` 验证。提示内核未更新分区大小时，先核对分区表，再重启重试。
