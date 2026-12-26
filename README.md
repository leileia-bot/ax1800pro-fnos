# ax1800pro-fnos

> ⚠️ **半成品 / 实验性移植，暂未完成实机验证，仅封存备用，不建议日常使用。**
>
> 当前仅完成仓库搭建与首次云编译产物发布；fnOS 在 AX1800 Pro 上的启动、网络、存储、WiFi 与长期稳定性均未验证，后续按需再迭代。

为京东云无线宝「亚瑟」AX1800 Pro（RE-SS-01，高通 IPQ6000）适配飞牛 fnOS ARM64 的云编译仓库。

## 方案概览

- **用户态**：每次构建从飞牛官网下载最新 ARM64 `NanoPi R2S` 镜像，仅提取其中的 fnOS Debian 12 rootfs 分区（btrfs），转换为 ext4 初始镜像（7GiB），不裁剪 fnOS 核心服务。
- **内核**：复用 `ax1800pro-iNextOS` 已验证的主线 Linux 6.18.70 + OpenWrt qualcommax/generic/backport 板级补丁 + 亚瑟 DTS，开启 eMMC、有线网卡、EDMA/PPE、ath11k WiFi、EXT4、USB 等。
- **板级覆盖层**：`files/rootfs/` 提供 p29 rootfs、首次启动自动扩容、p26 swap、LAN `192.168.1.1/24`、DHCP（dnsmasq）、WAN DHCP（NetworkManager）、SSH（root/root）、LED 与 WiFi 校准提取。
- **启动方式**：板载 U-Boot 从 p16 加载 FIT 内核，内核直接以 `root=/dev/mmcblk0p29 rootfstype=ext4` 启动。
- **分区布局**：与 `ax1800pro-iNextOS` 一致：p16 内核 + p29 rootfs_large；安装脚本只写 p16 和 p29，不覆盖 p17/p18/p27/p28 过渡固件槽。

## Release 产物

| 文件 | 说明 |
| --- | --- |
| `fnos-kernel.itb` | IPQ6000 主线 FIT 内核（p16，cmdline root=p29） |
| `fnos-rootfs-ax1800pro.ext4.xz` | fnOS ARM64 rootfs ext4 初始镜像（写 p29，首次启动自动扩容） |
| `install-to-emmc.sh` | 在过渡固件中执行的安装脚本，不自动重启 |
| `mainline-kernel-version.txt` / `build-versions.txt` | 构建版本信息 |
| `sha256sums.txt` | 全部 Release 文件 SHA256 |

## 首次启动

- **LAN 地址**：`192.168.1.1/24`（网桥 `br-lan1`，桥接物理 LAN1/LAN2/LAN3；物理 WAN 口 `wan` 保持独立）。
- **DHCP**：dnsmasq 提供 `192.168.1.100-250` 地址池（无 DNS 监听，避免与 fnOS 服务冲突）。
- **Web 地址**：优先 `http://192.168.1.1:5666`，未监听再试 `http://192.168.1.1:8000`。
- **SSH**：`root@192.168.1.1`，默认密码 `root`。
- **存储**：p29 首次启动自动扩展到整分区；eMMC 其余分区在 fnOS 存储空间页面中查看/创建。
- **WiFi**：内核驱动、固件与校准提取已装入 rootfs；首版暂未启用 fnOS 用户态 WiFi AP，后续按实机日志迭代。

## 已知限制

- **项目状态：半成品。** 仅发布过首版云编译产物（`fnos-ax1800pro-20261226-104525`），尚未经过完整实机验证，当前暂停维护并封存。
- 亚瑟 ARM64 Cortex-A53 / 1GB 内存；fnOS 官方 ARM 建议 2GB 以上，本移植属于试验性适配。首版已屏蔽 Docker/containerd/libvirtd/minidlna/OVS 以节省内存。
- 主线内核 6.18 与 fnOS Debian 12 用户态的兼容性需实机验证；若启动卡住可通过 U-Boot 回退到过渡固件并保留串口日志。
- 刷写前请备份 p15 ART 与 eMMC 重要数据；不要在当前运行的 p29 系统内覆盖 p29 自身。

## 仓库结构

```text
ax1800pro-fnos/
├─ .github/workflows/build-fnos.yml   # 云编译、校验与发布 Release
├─ files/rootfs/                      # fnOS 板级覆盖层
├─ files/firmware/                    # IPQ6018 ath11k 固件
├─ files/dts/                         # AX1800 Pro DTS
├─ patches/                           # 主线内核板级补丁
├─ Config/                            # 内核基线校验
├─ scripts/                           # 解析/提取 rootfs、内核准备、安装脚本
├─ README.md
└─ FLASH.md
```
