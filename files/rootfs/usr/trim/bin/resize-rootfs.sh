#!/bin/bash
# 智能 rootfs 扩容脚本：跳过 UEFI 启动，仅支持 emmc/SD/USB，指定标记时扩容到99%，其他磁盘>32GB则扩容到28GB

set -e

# 禁用服务的函数
disable_service() {
    [[ ! -e /.trim-need_resize_rootfs ]] || rm -f /.trim-need_resize_rootfs
    [[ ! -e /.trim-need_resize_to_full_disk ]] || rm -f /.trim-need_resize_to_full_disk

    if systemctl is-enabled resize-rootfs.service >/dev/null 2>&1; then
        systemctl disable resize-rootfs.service >/dev/null 2>&1
        echo "Service resize-rootfs.service disabled"
    fi
}

# 检查 root 权限
[[ $EUID -ne 0 ]] && { echo "Error: root required"; exit 1; }

# 如果是 UEFI 启动则跳过
if [[ -d /sys/firmware/efi ]] && [[ ! -e /.trim-need_resize_rootfs ]] && [[ ! -e /.trim-need_resize_to_full_disk ]]; then
	echo "UEFI boot detected, skip"
	disable_service
	exit 0
fi

# 获取根设备
rootdev=$(findmnt -n -o SOURCE / | sed 's~\[.*\]~~')
echo "Root device: $rootdev"

# 跳过加密设备
[[ "$(lsblk -n -d -o TYPE "$rootdev")" == "crypt" ]] && { echo "Encrypted device not supported"; disable_service; exit 1; }

# 获取设备基础名称
devname=$(basename "$rootdev")
basedev=$(echo "$devname" | sed 's/p\?[0-9]*$//')

# 检查设备类型：仅支持 emmc/SD/USB
if [[ "$basedev" =~ ^mmcblk[0-9]+$ ]]; then
    devtype="mmc"
elif [[ "$basedev" =~ ^nvme[0-9] ]]; then
    devtype="nvme"
elif [[ "$basedev" =~ ^sd[a-z]+$ ]]; then
    devpath=$(udevadm info -q path -n "/dev/$basedev" 2>/dev/null || echo "")
    if [[ "$devpath" =~ ufshc ]] || ls "/sys/$devpath/device/subsystem/drivers" 2>/dev/null | grep -q "ufs"; then
        devtype="ufs"
    elif [[ "$devpath" =~ usb ]]; then
        devtype="usb"
    else
        echo "Non UFS/USB device, skip"
        disable_service
        exit 0
    fi
else
    echo "Unsupported device type, skip"
    disable_service
    exit 0
fi

echo "Device type: $devtype"

# 获取磁盘设备和信息
diskdevname=$(lsblk -n -d -o PKNAME "$rootdev")
[[ -z $diskdevname ]] && diskdevname=$(echo "$rootdev" | sed -e "s/^\/dev\///" | sed "s/p.*//")
diskdev="/dev/$diskdevname"

# 获取分区索引
partindex=$(echo "$rootdev" | sed "s|^$diskdev||" | sed 's/^p//')
[[ -n "$(echo "$partindex" | tr -d '[:digit:]')" ]] && { echo "Invalid partition index"; exit 1; }

# 获取分区边界
partstart=$(parted "$diskdev" unit s print -sm | awk -F':' "NR>=3{if(\$1 == $partindex){print \$2}}" | sed 's/s//')
partend=$(parted "$diskdev" unit s print -sm | awk -F':' "NR>=3{if(\$1 == $partindex){print \$3}}" | sed 's/s//')
[[ -z "$partstart" || -z "$partend" ]] && { echo "Failed to get partition info"; exit 1; }

# 检查是否为最后一个分区
list=$(parted "$diskdev" unit s print -sm | awk -F':' "NR>=3{if(\$2 - $partstart > 0){print \$1}}")
[[ -n "$list" ]] && { echo "Not the last partition (handled by fnos-ax1800-growroot); skip"; disable_service; exit 0; }

# 获取磁盘容量和扇区大小
capacity=$(parted "$diskdev" unit s print -sm | awk -F':' 'NR==2{print $2}' | sed 's/s//')
sectorsize=$(parted "$diskdev" unit s print -sm | awk -F':' 'NR==2{print $4}')
disk_size_gb=$(( capacity * sectorsize / 1024 / 1024 / 1024 ))

echo "Disk: ${disk_size_gb}GB, partition: ${partstart}s-${partend}s"

# 如果指定标记存在，则扩容 rootfs 到 99%
resize_to_full_disk=0
if [[ -e /.trim-need_resize_to_full_disk ]]; then
    resize_to_full_disk=1
fi

# 如果目标磁盘超过 32 GB，则扩容 rootfs 大小到 28 GB
target_disk_size_gb=32
target_partition_gb=28

# 检查当前分区大小是否已经大于等于目标分区大小
current_partition_gb=$(( (partend - partstart) * sectorsize / 1024 / 1024 / 1024 ))
# 由于对齐等问题，计算出来的大小可能略小于目标分区大小（即 target_partition_gb - 1）
if [[ $resize_to_full_disk -eq 0 && $current_partition_gb -ge $((target_partition_gb - 1)) ]]; then
    echo "Partition already >= ${target_partition_gb}GB (${current_partition_gb}GB), no resize needed"
    disable_service
    exit 0
fi

# 检查 rootfs 占用率是否接近 96%
current_fssize=$(findmnt -n -b -o SIZE --target / 2>/dev/null || echo "0")
current_devsize=$(lsblk -n -d -b -o SIZE "/dev/$basedev" 2>/dev/null || echo "1")
if [[ $resize_to_full_disk -eq 0 && $current_fssize -gt 0 && $current_devsize -gt 0 ]]; then
    current_usage_percent=$(( 100 * current_fssize / current_devsize ))
    if [[ $current_usage_percent -ge 96 ]]; then
        echo "Filesystem already at ${current_usage_percent}% of the whole storage, no resize needed"
        disable_service
        exit 0
    fi
fi

# 确定目标大小
if [[ $resize_to_full_disk -eq 1 ]]; then
    echo "Full disk resize marker detected, resize to 99%"
    lastsector=$(( capacity * 99 / 100 ))
elif [[ $disk_size_gb -gt $target_disk_size_gb ]]; then
    echo "Disk > ${target_disk_size_gb}GB, resize to ${target_partition_gb}GB"
    lastsector=$(( target_partition_gb * 1024 * 1024 * 1024 / sectorsize ))
else
    echo "Disk <= ${target_partition_gb}GB, resize to 99%"
    lastsector=$(( capacity * 99 / 100 ))
fi

# 对齐到 16MiB
lastsector=$(( lastsector - (lastsector % (16 * 1024 * 1024 / sectorsize)) - 1 ))

# 检查是否需要扩容
[[ $lastsector -lt $partend ]] && { echo "Cannot shrink partition"; disable_service; exit 1; }
[[ $lastsector -eq $partend ]] && { echo "Already at target size"; disable_service; exit 0; }

echo "Resizing partition: ${partend}s -> ${lastsector}s"

# 使用 fdisk 调整分区大小
partnum=$(parted "$diskdev" unit s print -sm | awk 'END{print NR-2}')
fdisk_version=$(fdisk --version | awk '{print $NF}' | grep -oE "^[[:digit:]]\.[[:digit:]]+")

if [[ $partnum == 1 ]] && awk "BEGIN{exit ! ($fdisk_version >= 2.27 )}"; then
    { echo d; echo n; echo p; echo "$partindex"; echo "$partstart"; echo "$lastsector"; echo w; } | fdisk "$diskdev" >/dev/null 2>&1
else
    { echo d; echo "$partindex"; echo n; echo p; echo "$partindex"; echo "$partstart"; echo "$lastsector"; echo w; } | fdisk "$diskdev" >/dev/null 2>&1
fi

# 更新分区表
partprobe "$diskdev" 2>/dev/null || echo "Warning: partprobe failed, may need reboot"
sleep 2

# 扩容文件系统
fstype="$(blkid -d -o value -s TYPE "$rootdev")"
echo "Resizing $fstype filesystem..."
if [[ $fstype == ext4 ]]; then
     resize2fs "$rootdev"
elif [[ $fstype == btrfs ]]; then
     btrfs filesystem resize max /
else
     echo "Error: unsupported filesystem: $fstype!"
     disable_service
     exit 1
fi

# 验证扩容结果
devsize=$(lsblk -n -d -b -o SIZE "$rootdev")
fssize=$(findmnt -n -b -o SIZE --target /)
usage_percent=$(( 100 * fssize / devsize ))

if [[ $usage_percent -lt 90 ]]; then
    echo "Warning: filesystem may need reboot to complete"
    exit 2
fi

echo "Resize completed: $(( fssize / 1024 / 1024 / 1024 ))GB / $(( devsize / 1024 / 1024 / 1024 ))GB"
df -h / | grep -v Filesystem

# 成功完成，禁用服务
disable_service
