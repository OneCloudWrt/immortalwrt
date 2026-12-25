# 参与贡献

欢迎提交实测记录、错误修复和文档改进。请围绕 WS1608 单网口 OpenClash 旁路由，每个 PR 聚焦一个问题。引入上游文件时保留版权信息，注明来源、commit 和修改理由。

提交前在仓库根目录执行：

```bash
python3 -m unittest discover -s tests -v
shellcheck -e SC1091 scripts/*.sh files/usr/sbin/* files/etc/init.d/* files/etc/uci-defaults/* files/etc/openclash/custom/*.sh files/usr/libexec/platform/*.sh
shellcheck -s dash -e SC1091,SC3040 files/lib/upgrade/platform.sh
shellcheck -s bash -e SC2034 files/usr/lib/onecloud-disk.sh
actionlint
```

单元测试使用模拟设备，不需要 sudo。升级测试优先使用 BusyBox ash，本地缺少 BusyBox 时使用 Bash。磁盘逻辑改动请覆盖失败路径。实机验证使用可清空的测试介质并保留恢复手段，注明未验证的项目。构建步骤见[构建指南](docs/building.md)。

板级适配、内核补丁及镜像布局由 [ImageBuilder 项目](https://github.com/OneCloudWrt/imagebuilder) 维护。
