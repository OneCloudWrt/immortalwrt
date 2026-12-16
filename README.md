# OneCloud ImmortalWrt eMMC (裸机直刷极简原版 + OpenClash)

面向迅雷玩客云 WS1608（Amlogic S805，32 位 ARM Cortex-A5，`arm_cortex-a5_vfpv4`，8GB eMMC）的**裸机直刷 eMMC 专用 ImmortalWrt 25.12 + OpenClash** 自动编译仓库。

## 特点

- **纯官方 Release 源码**：默认基于 [`immortalwrt/immortalwrt`](https://github.com/immortalwrt/immortalwrt) 官方稳定 Release Tag `v25.12.2`（Linux 6.12，官方 `feeds.conf.default` 自动锁定对应发行版 commits），无个人魔改、无额外第三方 feeds。
- **仅预装 OpenClash**：保留官方原版 LuCI（Bootstrap 主题）+ 简体中文 + `luci-app-openclash` 及其在裸机内核下运行所需的全部 `firewall4 / nftables / TProxy / TUN` 内核模块与 `dnsmasq-full` / `curl` / `bash` / `ruby` 依赖。
- **内置 Meta 核心**：构建时自动预置最新版 `mihomo`（`linux-armv7`）到 `/etc/openclash/core/clash_meta`，刷入即可启动。
- **双镜像自动产出**：
  - `immortalwrt-onecloud-emmc.burn.img.xz`：集成 [`hzyitc/u-boot`](https://github.com/hzyitc/u-boot) 底包，使用 [`hzyitc/AmlImg`](https://github.com/hzyitc/AmlImg) 封包并附带 SHA1 分区校验，可直接用 **Amlogic USB Burning Tool** 线刷进 eMMC。
  - `immortalwrt-onecloud-emmc.img.gz`：标准双分区裸盘镜像（FAT32 `boot` + ext4 `rootfs`），支持 `dd` 写入或刻录到 U 盘 / TF 卡启动。
- **内置两个独立手动运维脚本（绝不自动执行）**：
  - `expand-rootfs`（手动扩容脚本）：按需手动执行，将当前根分区所在介质（eMMC / U 盘 / TF 卡）在线扩容至完整容量，绝不在开机时自动执行。
  - `install-to-emmc`（手动写入 eMMC 脚本）：从 U 盘 / TF 卡启动验证或配置好系统后，按需手动执行，将当前运行系统完整写入内置 8GB eMMC（保留 U-Boot，不砖机）。
- **单网口旁路由开箱即用**：首次启动自动配置 `eth0` 静态 IP、关闭 LAN DHCP/RA、关闭与 OpenClash TProxy/Fake-IP 冲突的流卸载、开启 LAN 动态伪装（`masq`）；root 密码默认为空。
- **官方软件源原生匹配**：`CPU_SUBTYPE=vfpv4`，与 ImmortalWrt 25.12 官方 `arm_cortex-a5_vfpv4` `apk` 软件源完全一致。

## 构建方法

1. 将本仓库推送到你自己的 GitHub 仓库。
2. 打开仓库的 **Actions** → **Build OneCloud ImmortalWrt eMMC Firmware** → 点击 **Run workflow**。
3. 按需填写默认 `lan_ip` / `lan_gw`（默认 `192.168.31.250` / `192.168.31.1`），等待编译完成后在 **Releases** 下载镜像。

## 刷入玩客云 eMMC

### 方式一：Amlogic USB Burning Tool 线刷（推荐，全新/救砖通用）

1. 在 Releases 下载 `immortalwrt-onecloud-emmc.burn.img.xz` 并解压得到 `immortalwrt-onecloud-emmc.burn.img`。
2. 在 Windows 上安装 **Amlogic USB Burning Tool**（建议使用 `v2.1.6.8` 等经典稳定版），点击 **文件 → 导入烧录包** 加载 `.burn.img`。
3. 勾选 **擦除 flash（普通擦除）** 与 **擦除 bootloader**，点击 **开始**。
4. 准备一根双公头 USB 数据线：
   - 玩客云断电，短接主板对应版本的刷机触点（如果此前已刷过 `hzyitc/u-boot`，可直接插线通电等待 1 秒检测 USB Burn，无需拆机短接）。
   - 用双公头 USB 线连接电脑和玩客云**靠近 HDMI 接口**的 USB 口，随后接通电源。
5. 进度条走到 100% 提示烧录成功后，先点击 **停止**，再拔掉 USB 线与电源。
6. 接上网线并重新通电：开机期间红灯亮起，系统启动就绪后变为蓝灯。

### 方式二：U 盘 / TF 卡启动体验，再一键写入内置 eMMC（免拆机，需已刷 `hzyitc/u-boot`）

1. 在 Releases 下载 `immortalwrt-onecloud-emmc.img.gz`，用 `balenaEtcher` 或 `dd` 写入 U 盘或 TF 卡。
2. 插入玩客云并通电（已刷 `hzyitc/u-boot` 会按 **USB → TF 卡 → eMMC** 顺序自动引导；从 U 盘启动时不会自动扩容 U 盘，也不会改动内置 eMMC）。
3. 如想把系统（含已配好的 OpenClash 订阅与网络设置）完整写入内置 8GB eMMC，SSH 登录后直接运行：
   ```bash
   install-to-emmc
   ```
   按提示输入 `yes` 确认，脚本会自动保留 U-Boot 引导、格式化内置 eMMC 的 `boot` + `rootfs`（直接满容量），并将当前系统完整克隆写入 eMMC。
4. 完成后执行 `poweroff`，拔掉 U 盘/TF 卡并重新通电，即可从内置 eMMC 启动。

> 如果你希望长期直接运行在大容量 U 盘 / TF 卡上，可按需手动执行 `expand-rootfs` 扩容当前 U 盘/TF 卡根分区。

## 首次登录与验证

1. 浏览器访问 `http://192.168.31.250`（或你在 Actions 中自定义的 `lan_ip`），用户名 `root`，默认无密码，请首次登录后立即设置密码。
2. 按需通过 SSH 执行内置脚本：
   - **手动扩容当前根分区**（例如线刷 `.burn.img.xz` 进 eMMC 后，将初始 512MB 扩满至 ~7.2GB；或 U 盘启动后扩满 U 盘）：
     ```bash
     expand-rootfs
     df -h /
     ```
   - **从 U 盘 / TF 卡写入内置 eMMC**：
     ```bash
     install-to-emmc
     ```
3. 进入 **服务 → OpenClash**，导入订阅配置并启动即可（已内置 `clash_meta` 核心）。

## 目录结构

```text
.
├── .github/workflows/build.yml        # GitHub Actions 自动编译与封包流水线
├── config/onecloud.config             # ImmortalWrt 25.12 极简 eMMC + OpenClash 配置
├── files/
│   ├── etc/uci-defaults/
│   │   └── 99-onecloud-init           # 首次开机旁路由初始化
│   └── usr/sbin/
│       ├── expand-rootfs              # 脚本 1：手动扩容当前根分区与 ext4
│       └── install-to-emmc            # 脚本 2：手动从 U 盘/TF 卡写入内置 eMMC
├── scripts/pack-emmc-burn.sh          # AmlImg + hzyitc/u-boot 线刷包封包脚本
└── target/linux/amlogic/              # 玩客云 S805 (meson8b) Linux 6.12 完整目标平台与引导脚本
```

## 致谢与参考

- [`immortalwrt/immortalwrt`](https://github.com/immortalwrt/immortalwrt)
- [`hzyitc/u-boot`](https://github.com/hzyitc/u-boot) (`onecloud` 分支) & [`hzyitc/AmlImg`](https://github.com/hzyitc/AmlImg) & [`hzyitc/armbian-onecloud`](https://github.com/hzyitc/armbian-onecloud)
- [`lxiaya/openwrt-onecloud`](https://github.com/lxiaya/openwrt-onecloud) & [`yangjianjun1/OpenWrt-OneCloud-immwrt-2512`](https://github.com/yangjianjun1/OpenWrt-OneCloud-immwrt-2512)
