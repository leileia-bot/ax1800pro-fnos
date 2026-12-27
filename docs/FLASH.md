# 刷机 / 安装说明

## 前提

设备已刷入配套 U-Boot，并处于过渡固件（槽 B）。通过过渡固件「固件安装器 → fnOS」写入 fnOS 专用 GPT：

- p27 过渡 1 GiB
- p28 下载区 3 GiB
- p29 fnOS rootfs 固定 10 GiB
- p30 fnOS 存储 `/vol1` 剩余空间

## 方式一：过渡固件网页安装器（推荐）

1. 进入过渡固件 Bootdeck / 固件安装器。
2. fnOS 条目选择最新 Release `fnos-ax1800pro-*`，由安装器下载并刷入 p16 + p29，并清空 p30 残留文件系统签名。
3. 重启后等待首次启动自动扩容（p29 9 GiB → 10 GiB）。
4. 首次进入 fnOS 后打开「系统设置 → 存储空间管理」，在内置盘上创建 Basic 存储空间（ext4），由 fnOS 原生格式化 p30 并挂载到 `/vol1`；创建完成后 Docker 才会在下次启动时自动启用（未挂载前 `docker.service` 通过条件跳过，不报 failed）。

## 方式二：SSH 手动安装

在过渡固件中把 Release 的 `fnos-kernel.itb`、`fnos-rootfs-ax1800pro.ext4.xz`、`install-to-emmc.sh` 放到 `/mnt/p28`，然后：

```sh
sh /mnt/p28/install-to-emmc.sh /mnt/p28/fnos-kernel.itb /mnt/p28/fnos-rootfs-ax1800pro.ext4.xz
reboot
```

说明：

- 脚本只写 p16 内核 + p29 rootfs，并清空 p30 残留文件系统签名；p30 的实际存储空间由首次启动后的 fnOS 存储管理页创建，不自动重启。
- 本版不内置 SSH 透传；系统启动后直接用 LAN/管理地址 SSH（root / root）即可，后续透传由用户自行通过 SSH 安装。

## 验证要点（适配 + 启动失败服务处理）

- `uname -r` 应为 `6.18.71`。
- `ip -br addr` 应看到 `br-lan1=192.168.1.1/24`，`wan` 由 NetworkManager 取得 DHCP；`nmcli device status` 应显示 `br-lan1` 连接 `ax1800-lan-bridge`、`lan1` 连接 `ax1800-lan1`，`eth0` 保持 unmanaged。
- `systemctl is-active fnos-ax1800-network fnos-ax1800-wifi-ap fnos-ax1800-wifi-5g fnos-ax1800-wifi-2g fnos-wifi-manager` 应为 `active`。
- `systemctl is-active fnos-ax1800-wifi-shortcut` 应为 `active (exited)`；fnOS 登录后桌面应出现 `WiFi 管理` 图标，点击在 fnOS 窗口内打开 `/wifi/` 登录页。
- 本机验证：`curl -I http://127.0.0.1:5666/wifi/` 应返回 `200`；直接访问 `:8099` 也应显示登录页，默认账号 `admin` / `fnoswifi`。
- 首次启动后 `fnos-ax1800-cal` 会自动重绑定 ath11k；`ip -br link` 应看到 `wlan0`、`wlan1` 为 `UP`，5G/2.4G hostapd 服务为 `active`。
- `/dev/trim-trashbin` 为 FIFO 占位文件，`trim_trashbind.service` 应为 `active (running)`；主线内核未包含 fnOS 私有回收站内核设备，因此仅避免服务重启循环，不恢复内核回收站联动。
- 在 fnOS 页面创建存储空间前，`/vol1` 不应在 `/etc/fstab` 中预挂载；创建成功后 `/vol1` 应为 fnOS 存储空间挂载点，且 `trim.mount` 中存在记录。
- `systemctl --failed` 应为空：存储空间创建完成后 `docker.service`、`docker.socket`、`exim4.service`、`nut-server.service`、`trim_trashbind.service` 为 `active`；`smartmontools.service` 因无 SMART 设备退出码 17 按成功结束（`inactive (dead)` / `Result=success`），`resize-rootfs.service` 在非最后分区场景下自行 disable 且干净退出。
- `/etc/docker/daemon.json` 自动生成并使用 `/vol1/docker` 数据目录；`docker info` 的 `Docker Root Dir` 应为 `/vol1/docker`。
- fnOS 原生服务/插件未被禁用；`mediasrv`、ZFS 等非启动失败类原生日志仍可能存在。