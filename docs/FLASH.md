# 刷机 / 安装说明

## 前提

设备已刷入配套的 `ax1800pro-bootkit` 双槽 U-Boot。通过过渡固件「固件安装器 → fnOS」写入统一 fnOS GPT 布局：

- p16 槽 A 内核、p17 槽 B 内核（各 64 MiB）
- p18 swap（2.5 GiB）
- p19 `rootfs_1` 过渡固件（1 GiB，固定公共区间）
- p20 fnOS rootfs（固定 10 GiB）
- p21 `fnos_data` 存储分区（剩余空间）

## 方式一：过渡固件网页安装器（推荐）

1. 进入过渡固件 Bootdeck / 固件安装器，选择 fnOS。
2. 安装器下载最新 Release `fnos-ax1800pro-*`，写入 p16 内核 + p20 rootfs，初始化 p18 swap，把 p21 格式化为 ext4（卷标 `fnos_data`），并切回槽 A。
3. 重启后等待首次启动把 p20 从 9 GiB 扩展到 10 GiB。
4. 打开 fnOS 管理页进入系统，打开「系统设置 → 存储空间管理」，使用 p21 创建 Basic 存储空间并挂载到 `/vol1`；创建完成后 Docker 才会在下次启动时自动启用（未挂载前 `docker.service` 通过条件跳过，不报 failed）。

## 方式二：SSH 手动安装

在槽 B 过渡固件中进入放有 Release 文件的目录后执行：

```sh
sh install-to-emmc.sh ./fnos-kernel.itb ./fnos-rootfs-ax1800pro.ext4.xz
reboot
```

说明：

- 脚本通过 `fwgpt detect /dev/mmcblk0` 校验当前为 `fnos` 布局，写入 p16 内核 + p20 rootfs，初始化 p18 swap，格式化 p21 为 ext4（卷标 `fnos_data`），执行 `fwgpt bootslot 0` 切回槽 A；不自动重启。
- 本版不内置 SSH 透传；后续需要时由用户自行通过 SSH 安装。

## 验证要点（轻 NAS / 启动失败服务处理）

- `uname -r` 应为 `6.18.71`，`findmnt /` 应指向 `/dev/mmcblk0p20`，`swapon --show` 应包含 `/dev/mmcblk0p18`。
- `/dev/trim-trashbin` 为 FIFO 占位文件，`trim_trashbind.service` 应为 `active (running)`；主线内核未包含 fnOS 私有回收站内核设备，因此仅避免服务重启循环，不恢复内核回收站联动。
- 在 fnOS 页面创建存储空间前，`/vol1` 不应在 `/etc/fstab` 中预挂载；创建成功后 `/vol1` 应为 fnOS 存储空间挂载点，且 `trim.mount` 中存在记录。
- `systemctl --failed` 应为空：存储空间创建完成后 `docker.service`、`docker.socket`、`exim4.service`、`nut-server.service`、`trim_trashbind.service` 为 `active`；`smartmontools.service` 因无 SMART 设备退出码 17 按成功结束（`inactive (dead)` / `Result=success`），`resize-rootfs.service` 在非最后分区场景下自行 disable 且干净退出。
- `/etc/docker/daemon.json` 自动生成并使用 `/vol1/docker` 数据目录；`docker info` 的 `Docker Root Dir` 应为 `/vol1/docker`。
- fnOS 原生服务/插件未被禁用；`mediasrv`、ZFS 等非启动失败类原生日志仍可能存在。
