# 通过 LuCI 上传固件

仅适用于从内置 eMMC 启动的玩客云 WS1608。使用 ImmortalWrt 自带的 **系统 → 备份与升级 → 刷写新的固件**。无需 U 盘。当前实现已做模拟测试，尚未完成实机刷写验证。首次验证请用可清空、能[线刷恢复](flashing.md#windows-线刷)的设备。

旧版平台脚本仅接受 512 MiB 根镜像。上传 128 MiB 版本前，请先核对并更新 `/lib/upgrade/platform.sh`。更新后不再接受 512 MiB 旧包。

## 上传步骤

1. 在「备份与升级」下载配置备份，另存重要文件。检查备份清单中是否包含所需的网络、登录和 OpenClash 配置。妥善保管含密码和订阅的备份。
2. 从同一 [Release](https://github.com/OneCloudWrt/immortalwrt/releases) 下载 `onecloud-<版本>.sysupgrade.tar` 和 `sha256sums.txt`，按[校验说明](flashing.md#校验下载)核对 SHA256。只用可信来源的包，包内校验和只检查文件完整性。
3. 直接上传 `*.sysupgrade.tar`，无需解压。核对页面显示的摘要，按需勾选「保留配置」。遇到校验错误请停止，切勿强制刷写。外置启动镜像 `*.img.gz` 和线刷镜像 `*.burn.img.xz` 均不能用于此入口。
4. 确认刷写后会断网并自动重启。保持供电，等待设备重新上线。保留配置时使用原管理地址与密码，否则使用新版本发行说明中的地址与初始密码，首次登录后立即修改。检查 LAN、DNS、OpenClash 及根分区容量。

升级覆盖根文件系统和 boot 分区中的 uImage、dtb、boot.scr，保留 U-Boot 和分区表。保留配置沿用原生 sysupgrade 备份清单，未备份的数据和另装的软件会丢失。固件不预装 mihomo。备份可能包含旧核心，升级后请[检查并更新核心](../README.md#更新-mihomo)。缺少核心时，OpenClash 启动时会尝试联网下载。刷写中断可能需要线刷。

## 首次接入旧版固件

r16.1 及更早的本项目固件缺少平台脚本，单独上传新包无法启用入口。新版固件已内置脚本。首次接入需同时更新共享磁盘库和升级脚本。以下命令仅用于已有本项目磁盘工具、同为 25.12.2 的旧版 eMMC 系统。在可信源码的仓库根目录执行一次，按需替换管理地址。先核对 SSH 主机身份。

```sh
COPYFILE_DISABLE=1 tar -C files -cf - usr/lib/onecloud-disk.sh lib/upgrade/platform.sh |
ssh root@192.168.1.250 '
    set -e
    test -s /usr/lib/onecloud-disk.sh
    test -f /lib/upgrade/stage2
    test ! -e /lib/upgrade/platform.sh
    test "$(cat /tmp/sysinfo/board_name)" = thunder,onecloud
    tmp=$(mktemp -d /lib/upgrade/.onecloud.XXXXXX)
    tar -xf - -C "$tmp"
    cd "$tmp"
    test -s usr/lib/onecloud-disk.sh
    test -s lib/upgrade/platform.sh
    /bin/ash -n usr/lib/onecloud-disk.sh
    /bin/ash -n lib/upgrade/platform.sh
    chmod 644 usr/lib/onecloud-disk.sh lib/upgrade/platform.sh
    mv usr/lib/onecloud-disk.sh /usr/lib/
    mv lib/upgrade/platform.sh /lib/upgrade/
    cd /
    rmdir "$tmp/usr/lib" "$tmp/usr" "$tmp/lib/upgrade" "$tmp/lib" "$tmp"
'
```

刷新 LuCI 页面即可检查入口。不需重启。若已有平台脚本，先核对版本，不要直接覆盖。可在路由器上用 `sysupgrade -T /tmp/firmware.bin` 对上传到该路径的升级包做只读预检。

## 维护与验证

构建从同一份已检查的 ext4 镜像和 FAT 启动文件生成升级包。原生校验器通过 fwtool 元数据检查设备兼容性。平台脚本核对板型、根设备、[分区布局](flashing.md#迁移到-emmc)、内存和 `/tmp` 可用空间。由于 S805 硬件看门狗上限为 8 秒，而 `procd` 会同步执行预检，预检阶段使用 `stat`（`ls -Lln`）读取文件大小并仅核对包内 SHA256、启动文件魔数、gzip 尾部解压长度和 ext4 魔数（约 3.5 秒完成）；系统开机后同时将 `procd` 喂狗间隔设为 1 秒，留出充足余量。

原生 stage2 切入内存后由 `/sbin/upgraded` 持续喂狗，此时在写入 eMMC 前独立完成 128 MiB 根镜像全量解压与 CRC 校验，并复检设备身份和挂载状态，确认三个启动文件均为普通文件后才覆盖根分区。写入后回读比较，检查 ext4 并将文件系统恢复至原分区容量，最后替换并核对启动文件。保留配置时由 preinit 恢复 `sysupgrade.tgz`，跳过本项目的网络和代理初始化。若恢复后 root 密码为空，仍会设置初始密码，请立即修改。

发布前在测试机分别验证保留配置和全新安装，检查重启后能否再次从 LuCI 升级。实测结果记录到[兼容性文档](compatibility.md)。
