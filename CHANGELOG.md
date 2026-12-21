# 更新记录

## 未发布

- 默认仅关闭 `eth0` 的 `rx-gro-list`，保留普通 GRO，改善国内直连下载速度。
- 将调频工作线程绑定到 CPU0，RPS 默认使用 CPU1、CPU2，网卡中断绑定到 CPU3。

- 修正 904 补丁格式，显式生成 FAT32 boot 分区。
- 增加 eMMC 安装预检、备份和目标身份检查。布局不符时要求显式选择重新分区。
- 扩容失败返回错误，首次配置按名称选择 LAN 防火墙区域。
- 统一为内置 OpenClash 和 mihomo 的旁路由固件，默认 Redir-Host，由用户手动启用 OpenClash。
- 使用 schedutil 调频，显式关闭 UCLAMP_TASK，避免内核构建等待交互输入。
- 手动构建 main 分支后自动校验并发布正式 Release。
