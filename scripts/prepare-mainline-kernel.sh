#!/usr/bin/env bash
# Prepare Linux source for JDCloud AX1800 Pro (IPQ6000 / RE-SS-01) running fnOS.
# Base: official NanoPi R3S LTS fnOS 1.2.1011 rootfs + mainline AX1800 Pro kernel.
set -euo pipefail

KERNEL_DIR=${1:?usage: prepare-mainline-kernel.sh <linux-source-dir>}
REPO=$(cd "$(dirname "$0")/.." && pwd)
KC="$KERNEL_DIR/.config"
cd "$KERNEL_DIR"

echo "=== applying generic backport patches ==="
backport_count=0
for p in "$REPO"/patches/backport/*.patch; do
  patch -p1 --forward --batch --no-backup-if-mismatch < "$p" >/dev/null
  backport_count=$((backport_count + 1))
done
[ "$backport_count" -eq 7 ] || { echo "ERROR: expected 7 backport patches, got $backport_count"; exit 1; }

echo "=== applying generic pending patches ==="
generic_count=0
for p in "$REPO"/patches/generic/*.patch; do
  patch -p1 --forward --batch --no-backup-if-mismatch < "$p" >/dev/null
  generic_count=$((generic_count + 1))
done
[ "$generic_count" -eq 26 ] || { echo "ERROR: expected 26 generic patches, got $generic_count"; exit 1; }

echo "=== applying qualcommax patches ==="
qc_count=0
for p in "$REPO"/patches/qualcommax/*.patch; do
  patch -p1 --forward --batch --no-backup-if-mismatch < "$p" >/dev/null
  qc_count=$((qc_count + 1))
done
[ "$qc_count" -eq 134 ] || { echo "ERROR: expected 134 qualcommax patches, got $qc_count"; exit 1; }
echo "applied backport=$backport_count generic=$generic_count qualcommax=$qc_count"
grep -q '"qcom,ath11k-fw-memory-mode"' drivers/net/wireless/ath/ath11k/core.c
grep -q 'WMI_WMM_PARAM_TYPE_LEGACY' drivers/net/wireless/ath/ath11k/wmi.c
grep -q 'M3_DUMP_REGION_TYPE' drivers/net/wireless/ath/ath11k/qmi.c

echo "=== overlaying qualcommax board files and RE-SS-01 DTS ==="
cp -a "$REPO/files/kernel/." .
cp -f "$REPO/files/dts/ipq6000-re-ss-01.dts" arch/arm64/boot/dts/qcom/ipq6000-re-ss-01.dts
python3 - <<'PY'
from pathlib import Path
mk = Path('arch/arm64/boot/dts/qcom/Makefile')
s = mk.read_text()
if 'ipq6000-re-ss-01.dtb' not in s:
    old = 'dtb-$(CONFIG_ARCH_QCOM)\t+= ipq6018-cp01-c1.dtb'
    assert old in s, 'unexpected qcom Makefile dtb line'
    s = s.replace(old, old + ' ipq6000-re-ss-01.dtb', 1)
    mk.write_text(s)
PY
grep -q 'ipq6000-re-ss-01.dtb' arch/arm64/boot/dts/qcom/Makefile
grep -A4 'swport2: port@2 {' arch/arm64/boot/dts/qcom/ipq6000-re-ss-01.dts | grep -q 'label = "lan3";'
grep -A4 'swport3: port@3 {' arch/arm64/boot/dts/qcom/ipq6000-re-ss-01.dts | grep -q 'label = "lan2";'
grep -A4 'swport4: port@4 {' arch/arm64/boot/dts/qcom/ipq6000-re-ss-01.dts | grep -q 'label = "lan1";'
grep -A4 'swport5: port@5 {' arch/arm64/boot/dts/qcom/ipq6000-re-ss-01.dts | grep -q 'label = "wan";'
grep -A2 '&nss_region {' arch/arm64/boot/dts/qcom/ipq6000-re-ss-01.dts | grep -q 'status = "disabled";'
grep -A4 '&wifi {' arch/arm64/boot/dts/qcom/ipq6000-re-ss-01.dts | grep -q 'status = "disabled";'

echo "=== configuring fnOS kernel ==="
# arm64 defconfig + disable other SoC platforms + full IPQ6018 + fnOS feature fragment.
# No trim fragment: keep full networking/storage/virtualization support for fnOS features.
make ARCH=arm64 defconfig >/dev/null
scripts/kconfig/merge_config.sh -m -O . .config "$REPO/kernel.unsupported.config" "$REPO/kernel.config" "$REPO/kernel.fnos.config" >/dev/null
make ARCH=arm64 olddefconfig >/dev/null

echo "=== verifying fnOS kernel config ==="
python3 "$REPO/scripts/verify-fnos-config.py" "$KC"