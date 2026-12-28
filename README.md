# ax1800pro-fnos

京东云 AX1800 Pro（IPQ6000 / RE-SS-01）fnOS ARM64 适配仓库。

本版定位为 **单 LAN 桥接客户端的轻 NAS**：不承担路由、NAT、DHCP 服务或 WiFi AP。`lan1/lan2/lan3/wan` 全部作为 LAN 交换口加入 `br-lan1`，由现有主路由（如 iNextOS）负责拨号、DHCP 与 WiFi；fnOS 只提供 Web / SMB / 存储 / Docker 等 NAS 功能。

- 用户态基座：官方 **友善 NanoPi R3S LTS** fnOS `1.2.1011` 镜像（`fnos_Mainland-PE_arm_1.2.1011_nanopi-r3s-lts_3132.img.gz`，1.95 GB，MD5 `39a6a69391d959d2f68d8db218f3d86f`）里的 btrfs rootfs。
- 内核：kernel.org 主线 Linux `6.18.71` + AX1800 Pro IPQ6018 板级补丁/DTS；保留完整 fnOS 功能内核配置，不裁剪内核。
- **不集成反向 SSH 透传 / ntfy / Pinggy**；后续需要时自行通过 SSH 安装。
- **不屏蔽、不禁用任何 fnOS 插件或服务**；保留 fnOS 原生服务链路。
- **网络与硬件适配**：
  - **单 LAN 桥接客户端**：`lan1/lan2/lan3/wan` 四个物理口全部作为 `br-lan1` 的 bridge slave（可当四口 LAN 小交换机，任意口上联）；`br-lan1` 由 NetworkManager 作为 **DHCP 客户端**（IPv4/IPv6 auto）从现有主路由或光猫的局域网获取地址，不再固定 `192.168.1.1/24`。
  - **去掉路由/DHCP 职责**：移除独立 WAN 连接、IPv4 NAT、dnsmasq DHCP 服务、`ip_forward` 与 `br_netfilter`；`eth0` 是 DSA CPU conduit，保持 unmanaged。
  - **原生网络设置页说明**：fnOS 原生网络页按物理网口逐个展示，`lan1/lan2/lan3/wan` 作为 `br-lan1` 桥成员没有独立 IPv4，显示“DHCP 但地址为空”属正常；实际 DHCP 地址在排序靠后的 `br-lan1` 卡片上。直接使用原生页查看/管理 `br-lan1` 即可，不要编辑四个成员口；不要修改 `/usr/trim/www` 前端资产，fnOS 的 `trim_nginx` 会在检测到改动后停止服务并自动还原整套页面资源。
  - **WiFi 已禁用**：DTS `&wifi` 置为 `disabled`，`ath11k` 等无线模块不自动加载，不创建 `wlan0/wlan1`，不启动 hostapd，也不再下载安装 hostapd/iw/dnsmasq 或提供 8099 WiFi 管理页与 ART 校准服务。
- **已处理项**：
  - 主线内核不含 fnOS 私有 `/dev/trim-trashbin` 内核设备，使用 tmpfiles 创建 FIFO 占位 `/dev/trim-trashbin`，使 `trim_trashbind` 稳定驻留、不再每 5 秒重启（fnOS 私有回收站内核联动仍不可用）。
  - `exim4.service`：tmpfiles 预建 `/var/log/exim4`（`Debian-exim:adm` 0750），避免日志目录缺失导致启动 panic。
  - `nut-server.service`：drop-in 设置 `ALLOW_NO_DEVICE=true`，未配置 UPS 时正常启动。
  - `docker.service` / `docker.socket`：`/usr/trim/etc/dockermgr.conf` 预设 `data-root=1`，首次启动自动生成 `/etc/docker/daemon.json` 并使用 `/vol1/docker` 数据目录；docker 服务依赖 `fnos-volumes.service`，并通过 `ConditionPathIsMountPoint=/vol1` 等待 `/vol1` 挂载，未创建存储空间前跳过启动而不会 failed。
  - `smartmontools.service`：当前 eMMC 与 USB 均不提供 SMART，smartd 会以退出码 17 退出；drop-in 将服务改为 `Type=simple` 并把退出码 17 视为正常成功（服务状态为 `inactive (dead)`/`Result=success`，不伪造常驻），无可用设备时不再标记为 failed；接入兼容硬盘后 smartd 可正常常驻。
  - `resize-rootfs.service`：根分区 p29 后面存在 p30 存储分区时，脚本按“非最后分区”干净退出并自行 disable，不再留下 failed 状态（扩容由 `fnos-ax1800-growroot` 负责）。
- **仍保留的原生日志**：`mediasrv`、ZFS 等非启动失败类原生日志/告警保持原样，不屏蔽、不禁用对应服务；当前 `systemctl --failed` 已无失败单元。
- 只保留轻 NAS 必需的板级脚本：单 LAN 桥接准备（`fnos-ax1800-network`）、rootfs 扩容、状态灯、SSH host key 检查、存储卷挂载包装、槽位切换等。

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

- 形态：**单 LAN 桥接客户端的轻 NAS**；四个 RJ45 口（`lan1/lan2/lan3/wan`）都在 `br-lan1` 桥内，可当作四口小交换机使用；任意一个口接主路由 LAN（或光猫下带 DHCP 的局域网）即可上联，其余口可接电脑等设备。
- 形态补充：四个网口同属一个二层桥，lan 口下的终端设备由主路由/光猫直接分配地址并上网，不经过 fnOS 的 DHCP 或 NAT；为避免环路（桥未启用 STP），只用一个口接上游交换机/路由，其余口接终端设备。
- 地址：`br-lan1` 是 **DHCP 客户端**（IPv4/IPv6 auto），不再固定 `192.168.1.1/24`，也没有 DHCP 服务、NAT 或独立 WAN。请到主路由/光猫的 DHCP 客户端列表查看 fnOS 分配到的 IP（需要固定地址时在主路由侧做静态 DHCP 保留）。
- WiFi：已禁用，不创建 `wlan0/wlan1`，不启动 hostapd，无 `8099` WiFi 管理页；原 SSID/密码配置已移除。
- SSH：root / `root`，端口 22。
- fnOS 管理页：`http://<fnOS-IP>`（以主路由 DHCP 列表中的地址为准；首次启动按 fnOS 原生初始化流程操作）。
- 注意：本版不再以 `192.168.1.1` 作为管理地址；刷入后请从主路由 DHCP 列表找地址，避免与主路由固定 IP 冲突。

## 从 fnOS 返回过渡固件（槽 B）

fnOS 内置 `/usr/local/sbin/switch-bootslot-fnos.py`，SSH 登录 fnOS 后执行一条命令即可切回槽 B 并重启：

```sh
python3 /usr/local/sbin/switch-bootslot-fnos.py 1 && sync && reboot
```

脚本会同步改写主/备 BOOTCONFIG 的 `0:HLOS`、`rootfs`、`0:WIFIFW`，看到 `bootslot=1 written, matched=3` 后会自动重启进入槽 B（p17+p27）过渡固件。把参数改为 `0` 则切回槽 A（fnOS）。旧镜像若还没有该脚本，可通过 U-Boot Web failsafe 切回槽 B。

## 说明

- `/etc/device_info` 由 NanoPi R3S LTS 改为 AX1800 Pro 标识（`boot_brand=ax1800pro`、`boot_board=ax1800pro`、`boot_family=ipq60xx`、`boot_mode=uboot`）。
- 内核配置保留完整 fnOS 功能（不裁剪，`ath11k` 等模块仍可编译），但 DTS `&wifi` 已禁用且不自动加载无线模块，不会生成无线接口。
- rootfs 中 NanoPi R3S 原生 `/etc/modules-load.d/trim-*`、fnOS 系统服务及插件链接保持不动，不删除、不 mask。
- 内核配置校验见 `scripts/verify-fnos-config.py`，内核补丁准备见 `scripts/prepare-mainline-kernel.sh`。
