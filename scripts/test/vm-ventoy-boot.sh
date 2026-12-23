#!/usr/bin/env bash
# 用 qorch 自己的引导盘在 qemu(UEFI) 里起 live，全程零键盘：
#   盘上 EFI/BOOT/BOOTX64.EFI(grub) → 3s 自动选中 qorch 项 → 内核从盘内 ISO loopback
#   → 挂载 LABEL=VENTOY 到 /run/ventoy → systemd.run 执行盘上 QORCH/boot.sh
# 串口走双向 socket（guest 侧 ttyS0 有 archiso shell），调试时可直接写命令进去。
set -euo pipefail
DIR=${DIR:-/home/arch/qorch-work/vm}
IMG=${IMG:-$DIR/qorch-ventoy.img}
TGT=${TGT:-$DIR/target-q.raw}
VTC=${VTC:-$DIR/ventoy-raw.img}
SER=${SER:-$DIR/serial.sock}
QMP=${QMP:-$DIR/qmp.sock}
CODE=${CODE:-/usr/share/edk2/x64/OVMF_CODE.4m.fd}
VARS=${VARS:-/usr/share/edk2/x64/OVMF_VARS.4m.fd}

[ -f "$IMG" ] || { echo "缺引导盘 $IMG（先跑 scripts/test/make-boot-disk.sh）" >&2; exit 1; }
[ -f "$TGT" ] || qemu-img create -f raw "$TGT" 30G >/dev/null
[ -f "$VTC" ] || qemu-img create -f raw "$VTC" 4G >/dev/null
rm -f "$SER" "$QMP"
cp -f "$VARS" "$DIR/OVMF_VARS.fd"

exec qemu-system-x86_64 -machine q35,accel=kvm -cpu host -smp 4 -m 8192 \
  -drive if=pflash,format=raw,readonly=on,file="$CODE" \
  -drive if=pflash,format=raw,file="$DIR/OVMF_VARS.fd" \
  -drive file="$IMG",if=virtio,format=raw \
  -drive file="$TGT",if=virtio,format=raw \
  -drive file="$VTC",if=virtio,format=raw \
  -netdev user,id=net0 -device virtio-net-pci,netdev=net0 \
  -vga std -display gtk,gl=off \
  -serial unix:"$SER",server,nowait \
  -qmp unix:"$QMP",server,nowait
