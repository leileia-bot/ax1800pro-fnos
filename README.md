# ax1800pro-fnos

京东云 AX1800 Pro（IPQ6000 / RE-SS-01）fnOS ARM64 适配仓库。

本版以 **硬件/启动适配** 为主，并修复已确认的 WiFi 首次启动校准竞态、规避 `trim_trashbind` 重启循环，同时处理启动失败的 fnOS 原生服务：

- 用户态基座：官方 **友善 NanoPi R3S LTS** fnOS `1.2.1011` 镜像（`fnos_Mainland-PE_arm_1.2.1011_nanopi-r3s-lts_3132.img.gz`，1.95 GB，MD5 `39a6a69391d959d2f68d8db218f3d86f`）里的 btrfs rootfs。
- 内核：kernel.org 主线 Linux `6.18.71` + AX1800 Pro IPQ6018 板级补丁/DTS；完整 fnOS 功能配置，不裁剪内核。
- **不集成反向 SSH 透传 / ntfy / Pinggy**；后续需要时自行通过 SSH 安装。
- **不屏蔽、不禁用任何 fnOS 插件或服务**；保留 fnOS 原生服务链路。
- **已处理项**：
  - `fnos-ax1800-cal` 在写入 ART 校准文件后检查 `wlan0/wlan1`，若 ath11k 在首次启动时抢先加载失败则自动 unbind/bind 重新加载固件。
  - 主线内核不含 fnOS 私有 `/dev/trim-trashbin` 内核设备，使用 tmpfiles 创建 FIFO 占位 `/dev/trim-trashbin`，使 `trim_trashbind` 稳定驻留、不再每 5 秒重启（fnOS 私有回收站内核联动仍不可用）。
  - `exim4.service`：tmpfiles 预建 `/var/log/exim4`（`Debian-exim:adm` 0750），避免日志目录缺失导致启动 panic。
  - `nut-server.service`：drop-in 设置 `ALLOW_NO_DEVICE=true`，未配置 UPS 时正常启动。
  - `docker.service` / `docker.socket`：`/usr/trim/etc/dockermgr.conf` 预设 `data-root=1`，首次启动自动生成 `/etc/docker/daemon.json` 并使用 `/vol1/docker` 数据目录；docker 服务依赖 `fnos-volumes.service`，并通过 `ConditionPathIsMountPoint=/vol1` 等待 `/vol1` 挂载，未创建存储空间前跳过启动而不会 failed。
  - `smartmontools.service`：当前 eMMC 与 USB 均不提供 SMART，smartd 会以退出码 17 退出；drop-in 将服务改为 `Type=simple` 并把退出码 17 视为正常成功（服务状态为 `inactive (dead)`/`Result=success`，不伪造常驻），无可用设备时不再标记为 failed；接入兼容硬盘后 smartd 可正常常驻。
  - `resize-rootfs.service`：根分区 p29 后面存在 p30 存储分区时，脚本按“非最后分区”干净退出并自行 disable，不再留下 failed 状态（扩容由 `fnos-ax1800-growroot` 负责）。
- **仍保留的原生日志**：`mediasrv`、ZFS 等非启动失败类原生日志/告警保持原样，不屏蔽、不禁用对应服务；当前 `systemctl --failed` 已无失败单元。
- 只保留旧适配中让硬件可启动、可访问网络、可管理存储所必需的板级脚本（网卡桥接/WiFi AP/DHCP/NAT/ART 校准/rootfs 扩容/存储卷挂载包装）。

## 构建产物

GitHub Actions 工作流：`.github/workflows/build-fnos.yml`，支持 push `main`、手动触发，以及每月 1 日北京时间 08:00 的定时构建（cron `0 0 1 * *`）；每次构建后 `cleanup` 作业只保留最新一条 Release、Tag 与工作流运行记录。

Release 资产（过渡固件安装器按此名称拉取）：

- `fnos-kernel.itb`：FIT 内核（load/entry `0x40200000`，FIT < 64 MiB，p16 槽）
- `fnos-rootfs-ax1800pro.ext4.xz`：9 GiB 初始 ext4 rootfs（首次启动扩展到 p29 10 GiB）
- `install-to-emmc.sh`：在过渡固件内用 SSH 刷入 p16 内核 + p29 rootfs，并清理 p30 残留文件系统签名
- `build-versions.txt`、`sha256sums.txt`

## 分区前提

使用过渡固件仓库里统一的 **fnOS 专用 GPT**：

- p16：槽 A 内核（64 MiB）
- p27：过渡固件（1 GiB）
- p28：下载/工作区（3 GiB）
- p29：fnOS rootfs（固定 10 GiB）
- p30：fnOS 存储空间（剩余全部 eMMC）；不在 fstab 中自动挂载，首次启动登录 fnOS 后在「系统设置 → 存储空间管理」创建 Basic 存储空间（ext4），由 fnOS 原生格式化 p30 并记录/挂载到 `/vol1`；完成后后续启动由 `fnos-volumes.service` 按 `trim.mount` 挂载，Docker 再启动。p30 留空时不应直接在页面“格式化”已被适配层挂载的分区。

## 默认网络 / 登录

- WAN：物理 `wan` 口，NetworkManager DHCP
- LAN：物理 `lan1/lan2/lan3` 桥接到 `br-lan1`（192.168.1.1/24），`br-lan1` 与 `lan1/lan2/lan3` 由 NetworkManager 托管（`ax1800-lan-bridge` / `ax1800-lan*` 连接），dnsmasq DHCP + IPv4 NAT；`eth0` 是 DSA CPU conduit，保持 unmanaged
- WiFi AP 初始配置：
  - 5G：`wlan0`，CN，信道 36，80 MHz，默认配置 802.11ac（WiFi 5，默认关闭，不启用开机自启；可在 WiFi 管理页按需开启）
  - 2.4G：`wlan1`，CN，信道 1，20 MHz（默认关闭，不启用开机自启；可在 WiFi 管理页按需开启）
  - SSID：`AX1800Pro-fnOS`，默认密码 `12345678`
- **WiFi 默认策略**：**5G 和 2.4G 均默认关闭开机自启**，配置保留，可在 WiFi 管理页按需手动开启；5G 默认配置为 **802.11ac（WiFi 5）**。**WiFi 6（802.11ax）兼容性不佳**，不建议启用。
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