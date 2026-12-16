# 恢复与排障

| 现象 | 处理 |
|---|---|
| 无法访问管理页 | 检查网线及电脑静态 IP，按 build-info.json 中的地址访问。检查 IP 冲突，避免依赖本机 DHCP。 |
| 外置盘未启动 | 确认兼容 U-Boot、只接一块存储，检查 FAT 分区含 boot.scr、uImage、dtb。 |
| LuCI 概览没有温度 | 依次检查 `cat /sys/class/thermal/thermal_zone0/temp`、`/sbin/tempinfo`、`ubus call luci getTempInfo`。本项目使用官方 `autocore` 的脚本和权限文件。若替换过该软件包，确认安装版本包含玩客云适配。 |
| 安装预检失败 | 保留错误输出，用 lsblk、cat /proc/self/mountinfo 和 cat /proc/swaps 核对。先解决占用、容量或设备身份问题。 |
| 扩容失败 | 对照 lsblk 和 df -h / 区分分区与文件系统容量。不要在已挂载的根分区上强制修复。 |
| OpenClash 无法启动 | 确认选用 OpenClash 版，检查订阅、核心执行权限、时间、DNS 和插件日志。 |
| 刷写中断 | 不要继续格式化。保留错误日志及 /tmp 下的备份，先复制到其他设备。 |

若引导仍然可用，优先使用已验证的外置系统启动，先导出重要数据。若无法引导，确认主板版本、烧录模式、数据线和已知可用的恢复包后，再考虑[线刷](flashing.md#windows-线刷)。线刷可能覆盖数据及引导程序。不要把 4 MiB 引导备份直接覆盖到分区布局已变化的磁盘上。

反馈问题请附固件版本、主板版本、启动介质、错误步骤及脱敏日志。不要上传包含密码、订阅链接、设备 CID 或密钥的备份。
