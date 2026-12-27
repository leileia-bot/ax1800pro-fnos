#!/bin/sh
# fnOS AX1800 Pro（硬改 1GB 内存试验版）过渡固件安装脚本。
# 前提：已通过过渡固件「固件安装器 → fnOS GPT」写入 fnOS 专用 GPT：
#   p27 过渡 1GiB / p28 3GiB 下载区 / p29 固定 10GiB fnOS rootfs / p30 剩余空间 fnOS 存储
# 用法: sh install-to-emmc.sh /mnt/p28/fnos-kernel.itb /mnt/p28/fnos-rootfs-ax1800pro.ext4.xz
# 可选环境变量 EXPECT_ROOTFS_SHA256 校验 rootfs.xz；脚本不自动 reboot。
set -eu

KERNEL="${1:-/mnt/p28/fnos-kernel.itb}"
ROOTFS="${2:-/mnt/p28/fnos-rootfs-ax1800pro.ext4.xz}"
P28_START=8370176
P28_SIZE=6291456
P29_START=14661632
P29_SIZE=20971520
P30_START=35633152

dev_size() { cat "/sys/class/block/$1/size" 2>/dev/null || echo 0; }
dev_start() { cat "/sys/class/block/$1/start" 2>/dev/null || echo 0; }
gib_from_sectors() { awk -v s="${1:-0}" 'BEGIN { printf "%.2f", s * 512 / 1073741824 }'; }

[ "$(id -u)" = "0" ] || { echo "请用 root 执行"; exit 1; }
for p in p16 p27 p28 p29 p30; do [ -b "/dev/mmcblk0$p" ] || { echo "错误: 缺少 /dev/mmcblk0$p，请先通过过渡固件写入 fnOS 专用 GPT"; exit 1; }; done
N="$(dev_size mmcblk0)"
case "$N" in ''|*[!0-9]*) echo "错误: 无法读取 eMMC 总扇区"; exit 1 ;; esac
[ "$N" -gt $((P30_START + 2048)) ] || { echo "错误: eMMC 容量过小: $N"; exit 1; }
P30_SIZE=$((N - P30_START - 33))
P30_GIB="$(gib_from_sectors "$P30_SIZE")"
[ "$(dev_start mmcblk0p28)" = "$P28_START" ] && [ "$(dev_size mmcblk0p28)" = "$P28_SIZE" ] || { echo "错误: p28 不是 3GiB 下载分区"; exit 1; }
[ "$(dev_start mmcblk0p29)" = "$P29_START" ] && [ "$(dev_size mmcblk0p29)" = "$P29_SIZE" ] || {
  echo "错误: p29 不是固定 10GiB（期望 start=$P29_START size=$P29_SIZE，实际 start=$(dev_start mmcblk0p29) size=$(dev_size mmcblk0p29)）；请先写入 fnOS 专用 GPT 并重启回过渡固件"; exit 1; }
[ "$(dev_start mmcblk0p30)" = "$P30_START" ] && [ "$(dev_size mmcblk0p30)" = "$P30_SIZE" ] || {
  echo "错误: p30 不是 fnOS 数据分区（期望 start=$P30_START size=$P30_SIZE，实际 start=$(dev_start mmcblk0p30) size=$(dev_size mmcblk0p30)）"; exit 1; }
if grep -q '^/dev/mmcblk0p29 ' /proc/mounts; then echo "错误: p29 已挂载，请在过渡固件中执行"; exit 1; fi
if grep -q '^/dev/mmcblk0p30 ' /proc/mounts; then echo "错误: p30 已挂载，请先卸载"; exit 1; fi

[ -f "$KERNEL" ] || { echo "找不到内核: $KERNEL"; exit 1; }
[ -f "$ROOTFS" ] || { echo "找不到 rootfs: $ROOTFS"; exit 1; }
KSIZE=$(wc -c < "$KERNEL")
PSZ16=$(( $(dev_size mmcblk0p16) * 512 ))
echo "p16=$PSZ16 bytes, kernel=$KSIZE bytes"
[ "$PSZ16" -ge "$KSIZE" ] || { echo "错误: p16 小于内核"; exit 1; }

if [ -n "${EXPECT_ROOTFS_SHA256:-}" ]; then
  ACTUAL=$(sha256sum "$ROOTFS" | awk '{print $1}')
  echo "rootfs.xz SHA256: $ACTUAL"
  [ "$ACTUAL" = "$EXPECT_ROOTFS_SHA256" ] || { echo "错误: rootfs SHA256 不匹配"; exit 1; }
  echo "ROOTFS SHA256 OK"
fi

echo "== 写内核到 p16 =="
dd if="$KERNEL" of=/dev/mmcblk0p16 bs=4M conv=fsync

echo "== 写 fnOS rootfs 到 p29（10.00GiB 固定系统分区）=="
case "$ROOTFS" in
  *.xz) command -v xz >/dev/null 2>&1 || { echo "缺少 xz"; exit 1; }; xz -dc "$ROOTFS" | dd of=/dev/mmcblk0p29 bs=4M conv=fsync ;;
  *) dd if="$ROOTFS" of=/dev/mmcblk0p29 bs=4M conv=fsync ;;
esac
sync

echo "== 格式化 p30 为 fnOS 存储分区（ext4，${P30_GIB}GiB）=="
if command -v mkfs.ext4 >/dev/null 2>&1; then
  mkfs.ext4 -F -L fnos_data -m 1 /dev/mmcblk0p30
elif command -v mke2fs >/dev/null 2>&1; then
  mke2fs -t ext4 -F -L fnos_data -m 1 /dev/mmcblk0p30
else
  echo "警告: 找不到 mkfs.ext4/mke2fs，p30 将在 fnOS 首次启动时格式化"
fi
sync
echo "写入完成：p16 内核 + p29 rootfs（10GiB）+ p30 fnos_data（${P30_GIB}GiB）；未自动重启，请手动 reboot。"
