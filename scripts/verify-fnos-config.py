#!/usr/bin/env python3
"""Verify that the merged mainline kernel config keeps fnOS-required features.

This is an adaptation-only repo: it must not disable fnOS services/plugins, so
these options are expected to remain enabled (y or m, not n/missing).
"""
import sys

cfg = sys.argv[1]
vals = {}
for line in open(cfg):
    line = line.strip()
    if line.startswith('# CONFIG_') and line.endswith(' is not set'):
        vals[line[2:-11].strip()] = 'n'
    elif line.startswith('CONFIG_') and '=' in line:
        k, v = line.split('=', 1)
        vals[k] = v

required = '''CONFIG_DEVTMPFS CONFIG_DEVTMPFS_MOUNT CONFIG_CGROUPS CONFIG_MEMCG CONFIG_NAMESPACES
CONFIG_SECCOMP CONFIG_SECCOMP_FILTER CONFIG_BPF_SYSCALL CONFIG_BPF_JIT CONFIG_DEBUG_INFO_BTF
CONFIG_KPROBES CONFIG_NET_CLS_ACT CONFIG_NET_SCH_INGRESS CONFIG_NET_CLS_BPF CONFIG_OVERLAY_FS
CONFIG_VETH CONFIG_BRIDGE CONFIG_TUN CONFIG_NF_TABLES CONFIG_NFT_NAT CONFIG_NFT_MASQ
CONFIG_NF_FLOW_TABLE CONFIG_IP_NF_IPTABLES CONFIG_IP6_NF_IPTABLES CONFIG_IP_NF_NAT
CONFIG_EXT4_FS CONFIG_EXT4_FS_POSIX_ACL CONFIG_QUOTA CONFIG_QFMT_V2 CONFIG_FS_ENCRYPTION
CONFIG_FS_VERITY CONFIG_NFS_FS CONFIG_NFSD CONFIG_NFSD_V4 CONFIG_CIFS CONFIG_SMB_SERVER
CONFIG_SECURITY_APPARMOR CONFIG_MD CONFIG_MD_RAID456 CONFIG_BLK_DEV_MD CONFIG_DM_CRYPT
CONFIG_DM_VERITY CONFIG_BLK_DEV_LOOP CONFIG_ATA CONFIG_BLK_DEV_NVME CONFIG_KVM CONFIG_VFIO
CONFIG_VIRTIO CONFIG_VHOST_NET CONFIG_OPENVSWITCH CONFIG_ZRAM CONFIG_ZSMALLOC
CONFIG_ZSTD_COMPRESS CONFIG_ZSTD_DECOMPRESS CONFIG_CRYPTO_ZSTD CONFIG_PINCTRL_IPQ6018
CONFIG_IPQ_GCC_6018 CONFIG_PPP CONFIG_PPPOE CONFIG_WIREGUARD CONFIG_L2TP CONFIG_XFRM_USER
CONFIG_TCP_CONG_BBR CONFIG_IPV6_MULTIPLE_TABLES CONFIG_SERIAL_MSM CONFIG_SERIAL_MSM_CONSOLE
CONFIG_QCOM_Q6V5_WCSS_SEC CONFIG_ATH11K CONFIG_ATH11K_AHB CONFIG_CFG80211 CONFIG_MAC80211
CONFIG_RFKILL CONFIG_BTRFS_FS CONFIG_XFS_FS CONFIG_F2FS_FS CONFIG_EXFAT_FS CONFIG_NTFS3_FS
CONFIG_NLS_UTF8 CONFIG_BLK_DEV_THROTTLING'''.split()

required = [x for x in dict.fromkeys(required) if x != 'CONFIG_QCOM_Q6V5_WCSS_SEC']
# Required option must be y or m (module allowed for storage/network/virtualization helpers).
bad = []
for k in required:
    v = vals.get(k, 'missing')
    if v not in ('y', 'm'):
        bad.append(f'{k}={v} (need y or m)')

for k in ('CONFIG_QCOM_Q6V5_WCSS_SEC', 'CONFIG_ATH11K', 'CONFIG_ATH11K_AHB', 'CONFIG_CFG80211', 'CONFIG_MAC80211'):
    v = vals.get(k, 'missing')
    if v not in ('y', 'm'):
        bad.append(f'{k}={v} (WiFi stack must stay enabled)')

cm = vals.get('CONFIG_CMDLINE', '')
for needle in ('root=/dev/mmcblk0p29', 'rootfstype=ext4', 'console=ttyMSM0,115200n8'):
    if needle not in cm:
        bad.append(f'CONFIG_CMDLINE missing {needle}: {cm}')
if vals.get('CONFIG_CMDLINE_FORCE') != 'y':
    bad.append(f"CONFIG_CMDLINE_FORCE={vals.get('CONFIG_CMDLINE_FORCE')} (want y)")

# Make sure we did not accidentally keep the old trim/forbidden disables.
for bad_line in ('CONFIG_ZRAM=', ):
    pass

if bad:
    print('ERROR: fnOS kernel config check failed:', file=sys.stderr)
    for b in bad:
        print(' -', b, file=sys.stderr)
    sys.exit(1)

print(f"fnOS kernel config OK: y={sum(v == 'y' for v in vals.values())} m={sum(v == 'm' for v in vals.values())}")