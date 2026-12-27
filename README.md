# ax1800pro-fnos

京东云 AX1800 Pro（IPQ6000 / RE-SS-01）fnOS ARM64 适配仓库。

本版以 **硬件/启动适配** 为主，并修复已确认的 WiFi 首次启动校准竞态、规避 `trim_trashbind` 重启循环：

- 用户态基座：官方 **友善 NanoPi R3S LTS** fnOS `1.2.1011` 镜像（`fnos_Mainland-PE_arm_1.2.1011_nanopi-r3s-lts_3132.img.gz`，1.95 GB，MD5 `39a6a69391d959d2f68d8db218f3d86f`）里的 btrfs rootfs。
- 内核：kernel.org 主线 Linux `6.18.71` + AX1800 Pro IPQ6018 板级补丁/DTS；完整 fnOS 功能配置，不裁剪内核。
- **不集成反向 SSH 透传 / ntfy / Pinggy**；后续需要时自行通过 SSH 安装。
- **不屏蔽、不禁用任何 fnOS 插件或服务**；保留 fnOS 原生服务链路。
- **已处理项**：
  - `fnos-ax1800-cal` 在写入 ART 校准文件后检查 `wlan0/wlan1`，若 ath11k 在首次启动时抢先加载失败则自动 unbind/bind 重新加载固件。
  - 主线内核不含 fnOS 私有 `/dev/trim-trashbin` 内核设备，使用 tmpfiles 创建 FIFO 占位 `/dev/trim-trashbin`，使 `trim_trashbind` 稳定驻留、不再每 5 秒重启（fnOS 私有回收站内核联动仍不可用）。
- **仍保留的原生报错**：`mediasrv`、`docker.service`、`docker.socket`、ZFS 等报错原样保留，留待后续逐项处理。
- 只保留旧适配中让硬件可启动、可访问网络、可管理存储所必需的板级脚本（网卡桥接/WiFi AP/DHCP/NAT/ART 校准/rootfs 扩容/存储卷挂载包装）。

## 构建产物

GitHub Actions 工作流：`.github/workflows/build-fnos.yml`

Release 资产（过渡固件安装器按此名称拉取）：

- `fnos-kernel.itb`：FIT 内核（load/entry `0x40200000`，FIT < 64 MiB，p16 槽）
- `fnos-rootfs-ax1800pro.ext4.xz`：9 GiB 初始 ext4 rootfs（首次启动扩展到 p29 10 GiB）
- `install-to-emmc.sh`：在过渡固件内用 SSH 刷入 p16 内核 + p29 rootfs，并格式化 p30
- `build-versions.txt`、`sha256sums.txt`

## 分区前提

使用过渡固件仓库里统一的 **fnOS 专用 GPT**：

- p16：槽 A 内核（64 MiB）
- p27：过渡固件（1 GiB）
- p28：下载/工作区（3 GiB）
- p29：fnOS rootfs（固定 10 GiB）
- p30：fnOS 存储 `/vol1`（剩余全部 eMMC）

## 默认网络 / 登录

- WAN：物理 `wan` 口，NetworkManager DHCP
- LAN：物理 `lan1/lan2/lan3` 桥接到 `br-lan1`（192.168.1.1/24），dnsmasq DHCP + IPv4 NAT
- WiFi AP 默认启用：
  - 5G：`wlan0`，CN，信道 36，80 MHz，802.11ax（WiFi 6）
  - 2.4G：`wlan1`，CN，信道 1，20 MHz
  - SSID：`AX1800Pro-fnOS`，默认密码 `12345678`
- WiFi 管理页：`http://192.168.1.1:8099`，默认登录账号 `admin`，默认登录密码 `fnoswifi`
- SSH：root / `root`，端口 22
- fnOS 管理页：`http://192.168.1.1`（首次启动后按 fnOS 初始化流程操作）

## 从 fnOS 返回过渡固件（槽 B）

fnOS 内置 `/usr/local/sbin/switch-bootslot-fnos.py`，SSH 登录 fnOS 后执行一条命令即可切回槽 B 并重启：

```sh
python3 /usr/local/sbin/switch-bootslot-fnos.py 1 && sync && reboot
```

脚本会同步改写主/备 BOOTCONFIG 的 `0:HLOS`、`rootfs`、`0:WIFIFW`，看到 `bootslot=1 written, matched=3` 后会自动重启进入槽 B（p17+p27）过渡固件。把参数改为 `0` 则切回槽 A（fnOS）。旧镜像若还没有该脚本，可通过 U-Boot Web failsafe 切回槽 B。

## 说明

- `/etc/device_info` 由 NanoPi R3S LTS 改为 AX1800 Pro 标识（`boot_brand=ax1800pro`、`boot_board=ax1800pro`、`boot_family=ipq60xx`、`boot_mode=uboot`）。
- rootfs 中 NanoPi R3S 原生 `/etc/modules-load.d/trim-*`、fnOS 系统服务及插件链接保持不动，不删除、不 mask。
- 内核配置校验见 `scripts/verify-fnos-config.py`，内核补丁准备见 `scripts/prepare-mainline-kernel.sh`。