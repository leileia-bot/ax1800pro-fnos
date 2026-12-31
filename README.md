# ax1800pro-fnos

京东云 AX1800 Pro（IPQ6000 / RE-SS-01）fnOS ARM64 适配仓库。

本版定位为 **轻 NAS**：只提供 Web / SMB / 存储 / Docker 等 NAS 功能。

- 用户态基座：官方 **友善 NanoPi R3S LTS** fnOS `1.2.1011` 镜像（`fnos_Mainland-PE_arm_1.2.1011_nanopi-r3s-lts_3132.img.gz`，1.95 GB，MD5 `39a6a69391d959d2f68d8db218f3d86f`）里的 btrfs rootfs。
- 内核：kernel.org 主线 Linux `6.18.71` + AX1800 Pro IPQ6018 板级补丁/DTS；保留完整 fnOS 功能内核配置，不裁剪内核。
- **不集成反向 SSH 透传 / ntfy / Pinggy**；后续需要时自行通过 SSH 安装。
- **不屏蔽、不禁用任何 fnOS 插件或服务**；保留 fnOS 原生服务链路。
- **已处理项**：
  - 主线内核不含 fnOS 私有 `/dev/trim-trashbin` 内核设备，使用 tmpfiles 创建 FIFO 占位 `/dev/trim-trashbin`，使 `trim_trashbind` 稳定驻留、不再每 5 秒重启（fnOS 私有回收站内核联动仍不可用）。
  - `exim4.service`：tmpfiles 预建 `/var/log/exim4`（`Debian-exim:adm` 0750），避免日志目录缺失导致启动 panic。
  - `nut-server.service`：drop-in 设置 `ALLOW_NO_DEVICE=true`，未配置 UPS 时正常启动。
  - `docker.service` / `docker.socket`：`/usr/trim/etc/dockermgr.conf` 预设 `data-root=1`，首次启动自动生成 `/etc/docker/daemon.json` 并使用 `/vol1/docker` 数据目录；docker 服务依赖 `fnos-volumes.service`，并通过 `ConditionPathIsMountPoint=/vol1` 等待 `/vol1` 挂载，未创建存储空间前跳过启动而不会 failed。
  - `smartmontools.service`：当前 eMMC 与 USB 均不提供 SMART，smartd 会以退出码 17 退出；drop-in 将服务改为 `Type=simple` 并把退出码 17 视为正常成功（服务状态为 `inactive (dead)`/`Result=success`，不伪造常驻），无可用设备时不再标记为 failed；接入兼容硬盘后 smartd 可正常常驻。
  - `resize-rootfs.service`：根分区 p20 后面存在 p21 `fnos_data` 分区时，脚本按“非最后分区”干净退出并自行 disable，不再留下 failed 状态（扩容由 `fnos-ax1800-growroot` 负责）。
- **仍保留的原生日志**：`mediasrv`、ZFS 等非启动失败类原生日志/告警保持原样，不屏蔽、不禁用对应服务；当前 `systemctl --failed` 已无失败单元。
- 只保留轻 NAS 必需的板级脚本：rootfs 扩容、状态灯、SSH host key 检查、存储卷挂载包装、槽位切换等。

## 构建产物

GitHub Actions 工作流：`.github/workflows/build-fnos.yml`，支持 push `main`、手动触发，以及每月 1 日北京时间 08:00 的定时构建（cron `0 0 1 * *`）；每次构建后 `cleanup` 作业只保留最新一条 Release、Tag 与工作流运行记录。

Release 资产（过渡固件安装器按此名称拉取）：

- `fnos-kernel.itb`：FIT 内核（load/entry `0x40200000`，FIT < 64 MiB，p16 槽）
- `fnos-rootfs-ax1800pro.ext4.xz`：9 GiB 初始 ext4 rootfs（首次启动扩展到 p20 的 10 GiB）
- `install-to-emmc.sh`：在槽 B 过渡固件内用 SSH 写入 p16 内核 + p20 rootfs，初始化 p18 swap，把 p21 `fnos_data` 格式化为 ext4，并切回槽 A
- `build-versions.txt`、`sha256sums.txt`

## 分区前提

使用 `ax1800pro-bootkit` 的统一 **fnOS GPT 布局**：

- p16：槽 A 内核 `0:HLOS`（64 MiB）
- p17：槽 B 内核 `0:HLOS_1`（64 MiB）
- p18：swap（2.5 GiB，安装器初始化为 swap）
- p19：`rootfs_1` 过渡固件（1 GiB，固定公共区间）
- p20：fnOS rootfs（固定 10 GiB，首启由 growroot 从 9 GiB 扩展）
- p21：`fnos_data`（剩余全部 eMMC）；不在 fstab 中自动挂载，安装器先格式化为 ext4（卷标 `fnos_data`），首次启动登录 fnOS 后在「系统设置 → 存储空间管理」创建 Basic 存储空间并挂载到 `/vol1`；后续启动由 `fnos-volumes.service` 按 `trim.mount` 挂载，Docker 再启动。

## 默认登录

- SSH：root / `root`，端口 22。
- fnOS 管理页：`http://<fnOS-IP>`，首次启动按 fnOS 原生初始化流程操作。

## 当前网络状态

当前固件只开放 `wan` 单网口用于网络配置：首次启动时由上级路由器通过 DHCP 分配 IP 地址，NetworkManager 通过 `ax1800-wan` 自动获取 IPv4/IPv6。

`lan1`、`lan2`、`lan3`（以及 DSA 主口 `eth0`）只作为物理接口状态在 fnOS 原生网络设置页展示，不参与网口设置；它们均保持 unmanaged、无独立配置，其中 `eth0` 显示“连接中”、`lan1/lan2/lan3` 显示“未连接”属正常现象。原生页面固定展示全部物理接口，不提供隐藏开关。

## 从 fnOS 返回过渡固件（槽 B）

fnOS 内置 `/usr/local/sbin/switch-bootslot-fnos.py`，SSH 登录 fnOS 后执行一条命令即可切回槽 B 并重启：

```sh
python3 /usr/local/sbin/switch-bootslot-fnos.py 1 && sync && reboot
```

脚本会同步改写主/备 BOOTCONFIG 的 `0:HLOS`、`rootfs`，看到 `bootslot=1 written, matched=2` 后会自动重启进入槽 B（p17+p19）过渡固件。把参数改为 `0` 则切回槽 A（fnOS）。若镜像中尚无该脚本，可通过 U-Boot Web failsafe 切回槽 B。

## 说明

- `/etc/device_info` 由 NanoPi R3S LTS 改为 AX1800 Pro 标识（`boot_brand=ax1800pro`、`boot_board=ax1800pro`、`boot_family=ipq60xx`、`boot_mode=uboot`）。
- 内核配置保留完整 fnOS 功能，不裁剪。
- rootfs 中 NanoPi R3S 原生 `/etc/modules-load.d/trim-*`、fnOS 系统服务及插件链接保持不动，不删除、不 mask。
- 内核配置校验见 `scripts/verify-fnos-config.py`，内核补丁准备见 `scripts/prepare-mainline-kernel.sh`。
