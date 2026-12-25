# 更新记录

## 未发布

- 修复 LuCI 在线升级预检触发 S805 8 秒硬件看门狗复位的问题：预检改为 `stat` 测大小并快速核对 SHA256、ext4 魔数和 gzip 解压长度（约 3.5 秒），完整 512 MiB 解压与 CRC 校验改用 `dd bs=1M iflag=fullblock` 并在 stage2 写入前执行，同时将 `procd` 喂狗间隔调整为 1 秒。
- 默认移除 OpenClash 自动注入的 Mihomo 内置 `ntp`（由系统 `sysntpd` 统一对时），不覆写 `geodata_loader`，关闭无 WAN 口的 `intranet_allowed` 告警，并将 Geo/CHNRoute 自动更新错峰到周一 2–5 点。
- 首次启动禁用未使用的 `odhcpd` 服务并清理 ULA 前缀；对齐单队列 RFS 流表（4096），开启 `tcp_mtu_probing` 并将已建立 TCP 连接跟踪超时调至 3600 秒。
- 默认仅关闭 `eth0` 的 `rx-gro-list`，保留普通 GRO，改善国内直连下载速度。
- 将调频工作线程绑定到 CPU0，RPS 默认使用 CPU1、CPU2，网卡中断绑定到 CPU3。
- 修正 904 补丁格式，显式生成 FAT32 boot 分区。
- 增加 eMMC 安装预检、备份和目标身份检查。布局不符时要求显式选择重新分区。
- 扩容失败返回错误，首次配置按名称选择 LAN 防火墙区域。
- 旁路由固件仅内置 OpenClash 作为代理插件，默认 Redir-Host。在 128 MiB 根镜像中预装 ARMv7 版 mihomo，后续由 OpenClash 管理。
- 使用 schedutil 调频，显式关闭 UCLAMP_TASK，避免内核构建等待交互输入。
- 手动构建 main 分支后自动校验并发布正式 Release。
