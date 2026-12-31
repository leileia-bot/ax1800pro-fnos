#!/bin/sh
# fnOS AX1800 Pro 槽 B 过渡固件手动安装脚本。
# 前提：已通过 U-Boot / 过渡固件写入统一 fnOS GPT 布局：
#   p16 0:HLOS（槽 A 内核）、p17 0:HLOS_1（槽 B 内核）、p18 swap 2.5GiB、
#   p19 rootfs_1（过渡固件，1GiB）、p20 rootfs（固定 10GiB）、p21 fnos_data（自适应剩余空间）。
# 用法: cd 到 Release 文件目录后执行 sh install-to-emmc.sh [kernel.itb] [rootfs.ext4.xz]
# 可选环境变量 EXPECT_ROOTFS_SHA256 校验 rootfs.xz；脚本会切回槽 A，但不自动 reboot。
set -eu

KERNEL="${1:-./fnos-kernel.itb}"
ROOTFS="${2:-./fnos-rootfs-ax1800pro.ext4.xz}"
FWGPT=/usr/sbin/fwgpt

[ "$(id -u)" = "0" ] || { echo "请用 root 执行"; exit 1; }
[ -x "$FWGPT" ] || { echo "错误: 找不到 $FWGPT，请在 ax1800pro-bootkit 过渡固件中执行"; exit 1; }
[ -f "$KERNEL" ] || { echo "找不到内核: $KERNEL"; exit 1; }
[ -f "$ROOTFS" ] || { echo "找不到 rootfs: $ROOTFS"; exit 1; }

DETECT="$("$FWGPT" detect /dev/mmcblk0)" || { echo "错误: fwgpt detect 失败，请确认 eMMC GPT 存在"; exit 1; }
LAYOUT="$(printf '%s\n' "$DETECT" | sed -n 's/^layout=//p')"
[ "$LAYOUT" = "fnos" ] || {
  echo "错误: 当前 GPT 布局为 ${LAYOUT:-unknown}，不是 fnOS 布局；请先在过渡固件中切换/写入 fnOS GPT"; exit 1;
}
role_dev() { printf '%s\n' "$DETECT" | sed -n "s/^dev\\.$1=//p" | head -n 1; }
KERNEL_DEV="$(role_dev hlos)"
ROOTFS_DEV="$(role_dev rootfs)"
SWAP_DEV="$(role_dev swap)"
DATA_DEV="$(role_dev data)"
for d in "$KERNEL_DEV" "$ROOTFS_DEV" "$SWAP_DEV" "$DATA_DEV"; do
  [ -n "$d" ] && [ -b "$d" ] || { echo "错误: 角色分区设备缺失: $d（请检查 GPT）"; exit 1; }
done
echo "角色设备: kernel=$KERNEL_DEV rootfs=$ROOTFS_DEV swap=$SWAP_DEV data=$DATA_DEV"

if grep -q "^$ROOTFS_DEV " /proc/mounts; then
  echo "错误: rootfs 分区 $ROOTFS_DEV 已挂载，请在槽 B 过渡固件中执行"; exit 1
fi
if grep -q "^$DATA_DEV " /proc/mounts; then
  echo "错误: fnos_data 分区 $DATA_DEV 仍被挂载，请先卸载后重试"; exit 1
fi

KSIZE=$(wc -c < "$KERNEL")
KERNEL_BYTES=$(( $(blockdev --getsize64 "$KERNEL_DEV") ))
ROOTFS_BYTES=$(( $(blockdev --getsize64 "$ROOTFS_DEV") ))
DATA_BYTES=$(( $(blockdev --getsize64 "$DATA_DEV") ))
echo "$KERNEL_DEV=$KERNEL_BYTES bytes, kernel=$KSIZE bytes; rootfs=$ROOTFS_DEV($ROOTFS_BYTES); data=$DATA_DEV($DATA_BYTES)"
[ "$KERNEL_BYTES" -ge "$KSIZE" ] || { echo "错误: 内核分区小于内核文件"; exit 1; }

if [ -n "${EXPECT_ROOTFS_SHA256:-}" ]; then
  ACTUAL=$(sha256sum "$ROOTFS" | awk '{print $1}')
  echo "rootfs.xz SHA256: $ACTUAL"
  [ "$ACTUAL" = "$EXPECT_ROOTFS_SHA256" ] || { echo "错误: rootfs SHA256 不匹配"; exit 1; }
  echo "ROOTFS SHA256 OK"
fi

echo "== 写内核到 $KERNEL_DEV（槽 A p16）=="
dd if="$KERNEL" of="$KERNEL_DEV" bs=4M conv=fsync

echo "== 写 fnOS rootfs 到 $ROOTFS_DEV（固定 10GiB 系统分区）=="
case "$ROOTFS" in
  *.xz) command -v xz >/dev/null 2>&1 || { echo "缺少 xz，请先 apk add xz"; exit 1; }; xz -dc "$ROOTFS" | dd of="$ROOTFS_DEV" bs=4M conv=fsync ;;
  *) dd if="$ROOTFS" of="$ROOTFS_DEV" bs=4M conv=fsync ;;
esac

echo "== 初始化 swap 与 fnos_data 分区 =="
swapoff "$SWAP_DEV" 2>/dev/null || true
mkswap "$SWAP_DEV" >/dev/null
command -v mkfs.ext4 >/dev/null 2>&1 || { echo "缺少 mkfs.ext4，请先安装 e2fsprogs"; exit 1; }
mkfs.ext4 -F -L fnos_data -m 1 "$DATA_DEV" >/dev/null

echo "== 切回槽 A =="
"$FWGPT" bootslot 0
sync
echo "写入完成：$KERNEL_DEV 内核 + $ROOTFS_DEV fnOS rootfs（10GiB）；$SWAP_DEV 已初始化 swap，$DATA_DEV 已格式化为 ext4 卷标 fnos_data，可在 fnOS 存储空间管理页创建 Basic 存储空间并挂载到 /vol1；未自动重启，请手动 reboot。"
