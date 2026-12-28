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
4. 将设备的任意一个网口（`lan1/lan2/lan3/wan` 均可）接到主路由/光猫的 LAN 口，等待 `br-lan1` 通过 DHCP 取得地址；在主路由 DHCP 客户端列表中查看 fnOS 的 IP。
5. 浏览器打开 `http://<fnOS-IP>` 进入 fnOS，打开「系统设置 → 存储空间管理」，在内置盘上创建 Basic 存储空间（ext4），由 fnOS 原生格式化 p30 并挂载到 `/vol1`；创建完成后 Docker 才会在下次启动时自动启用（未挂载前 `docker.service` 通过条件跳过，不报 failed）。

## 方式二：SSH 手动安装

在过渡固件中把 Release 的 `fnos-kernel.itb`、`fnos-rootfs-ax1800pro.ext4.xz`、`install-to-emmc.sh` 放到 `/mnt/p28`，然后：

```sh
sh /mnt/p28/install-to-emmc.sh /mnt/p28/fnos-kernel.itb /mnt/p28/fnos-rootfs-ax1800pro.ext4.xz
reboot
```

说明：

- 脚本只写 p16 内核 + p29 rootfs，并清空 p30 残留文件系统签名；p30 的实际存储空间由首次启动后的 fnOS 存储管理页创建，不自动重启。
- 本版不内置 SSH 透传；系统启动后从主路由 DHCP 列表找到 fnOS 地址，直接 SSH（root / root）即可，后续透传由用户自行通过 SSH 安装。
- 本版为单 LAN 桥接客户端轻 NAS：不再提供 `192.168.1.1` 固定管理地址、WiFi AP、8099 WiFi 管理页、DHCP 服务或 NAT。

## 验证要点（轻 NAS / 单 LAN + 启动失败服务处理）

- `uname -r` 应为 `6.18.71`。
- `ip -br addr` 应看到 `br-lan1` 从现有局域网取得 DHCP 地址（如 `192.168.x.x/24`），不再是 `192.168.1.1/24`；`nmcli device status` 应显示 `br-lan1` 连接 `ax1800-lan-bridge`，`lan1/lan2/lan3/wan` 均为 `br-lan1` 的 bridge slave，`eth0` 保持 unmanaged。
- 主路由/光猫 DHCP 客户端列表应能看到 fnOS 主机；管理页和 SSH 都使用这个 DHCP 地址。
- `systemctl is-active fnos-ax1800-network` 应为 `active`；`fnos-ax1800-dhcp`、`fnos-ax1800-wifi-ap`、`fnos-ax1800-cal`、`fnos-wifi-manager` 等自建路由/WiFi/DHCP 服务应不存在且未启用。
- `ip -br link` 不应出现 `wlan0`、`wlan1`；没有 hostapd 进程，`8099` 端口不监听，也没有 `192.168.1.1` 管理地址。
- 不应有 NAT/MASQUERADE 规则（`nft list ruleset` 无 `fnos_ax1800_nat`），`sysctl net.ipv4.ip_forward` 不应由适配层强制置 1；`dnsmasq` 不应作为 LAN DHCP 服务运行。
- `/dev/trim-trashbin` 为 FIFO 占位文件，`trim_trashbind.service` 应为 `active (running)`；主线内核未包含 fnOS 私有回收站内核设备，因此仅避免服务重启循环，不恢复内核回收站联动。
- 在 fnOS 页面创建存储空间前，`/vol1` 不应在 `/etc/fstab` 中预挂载；创建成功后 `/vol1` 应为 fnOS 存储空间挂载点，且 `trim.mount` 中存在记录。
- `systemctl --failed` 应为空：存储空间创建完成后 `docker.service`、`docker.socket`、`exim4.service`、`nut-server.service`、`trim_trashbind.service` 为 `active`；`smartmontools.service` 因无 SMART 设备退出码 17 按成功结束（`inactive (dead)` / `Result=success`），`resize-rootfs.service` 在非最后分区场景下自行 disable 且干净退出。
- `/etc/docker/daemon.json` 自动生成并使用 `/vol1/docker` 数据目录；`docker info` 的 `Docker Root Dir` 应为 `/vol1/docker`。
- fnOS 原生服务/插件未被禁用；`mediasrv`、ZFS 等非启动失败类原生日志仍可能存在。
