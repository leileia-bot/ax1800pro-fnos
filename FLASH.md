# AX1800 Pro 刷入 fnOS 说明

> ⚠️ **半成品 / 实验性移植，未完成实机验证。** 当前仅封存首版云编译产物，刷入前请自行确认可接受回退与数据风险；不建议作为日常系统使用。

本仓库产出沿用 `ax1800pro-iNextOS` 的 p16+p29 统一分区布局，不需要重新刷 GPT：

- `p16`：FIT 内核（`fnos-kernel.itb`）
- `p29`：fnOS rootfs（`fnos-rootfs-ax1800pro.ext4.xz`，首次启动自动扩展到整分区）
- `p17/p18/p27/p28`：保留给槽 B 过渡固件、普通固件/IMWrt 与数据分区，安装脚本不会覆盖。

## 刷写步骤（在过渡固件 SSH 中）

1. 将 Release 中的 `fnos-kernel.itb`、`fnos-rootfs-ax1800pro.ext4.xz`、`install-to-emmc.sh`、`sha256sums.txt` 下载到路由器 `/mnt/p28`（或 `/tmp` 之外的持久目录）。
2. 校验：
   ```sh
   sha256sum -c sha256sums.txt
   ```
3. 确认 p29 未被挂载（必须在过渡固件中执行，不能运行在 fnOS 的 p29 上）：
   ```sh
   grep '^/dev/mmcblk0p29 ' /proc/mounts || echo "p29 未挂载"
   ```
4. 刷写（不自动重启）：
   ```sh
   sh install-to-emmc.sh /mnt/p28/fnos-kernel.itb /mnt/p28/fnos-rootfs-ax1800pro.ext4.xz
   ```
5. 看到「写入完成，未自动重启」后手动重启，U-Boot 从 p16 引导 fnOS。
6. 电脑接物理 LAN 口，访问 `http://192.168.1.1:5666`（或 `:8000`），SSH `root@192.168.1.1` 密码 `root`。

## 回退

U-Boot 切回槽 A 普通固件或槽 B 过渡固件即可；刷写脚本不修改 p17/p18/p27/p28，也不改 GPT。
