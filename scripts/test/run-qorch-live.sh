#!/usr/bin/env bash
# qorch · 干净可视化启动器（宿主侧）
#
# 与真机 Ventoy F6 的等价关系：
#   真机：Ventoy 引导官方 ISO 的 vmlinuz/initramfs，systemd.mount-extra 挂 U 盘 FAT，
#         systemd.run=/run/ventoy/QORCH/boot.sh
#   QEMU：-kernel/-initrd 直启同一个 ISO 里的内核，挂一张只放 QORCH/ 的小 FAT 盘，
#         传完全相同的内核参数。guest 侧路径一模一样。
#
# 不造 grub、不把 1.3G ISO 塞进 FAT 盘、不用 9p 迭代产物 —— 那三样都是弯路。
# 全程 -display gtk 窗口可视，串口日志落 serial-live.log。
set -euo pipefail

ROOT=${ROOT:-/home/arch/qorch}
WORK=${WORK:-/home/arch/qorch-work/vm}
ISO_DIR=${ISO_DIR:-/home/arch/qorch-work/iso}
ISO=${ISO:-$(ls -1 "$ISO_DIR"/archlinux-*-x86_64.iso 2>/dev/null | tail -1)}
FONT=${FONT:-/home/arch/qorch-work/fonts/wqy-microhei.ttc}
DATA="$WORK/qorch-data.img"
DATA_SIZE=${DATA_SIZE:-512M}
KEEP_DATA=${KEEP_DATA:-0}
TARGET="$WORK/qorch-target.qcow2"
K="$WORK/iso-boot/arch/boot/x86_64/vmlinuz-linux"
I="$WORK/iso-boot/arch/boot/x86_64/initramfs-linux.img"
SERIAL="$WORK/serial-live.log"

[ -f "$ISO" ] || { echo "缺 ISO: $ISO" >&2; exit 1; }
[ -f "$FONT" ] || { echo "缺字体: $FONT" >&2; exit 1; }
mkdir -p "$WORK"

# 1. 内核/initramfs 从 ISO 解一次
if [ ! -f "$K" ] || [ ! -f "$I" ]; then
  mkdir -p "$(dirname "$K")"
  bsdtar -xf "$ISO" -C "$WORK/iso-boot" arch/boot/x86_64/vmlinuz-linux arch/boot/x86_64/initramfs-linux.img
fi

# 2. 组装 payload + 5MB 字体
bash "$ROOT/scripts/make-ventoy-payload.sh" --iso "$ISO" >/dev/null

# 3. FAT 数据盘（LABEL=Ventoy）。默认 512M：留足 ~100 MiB 让 qoderclicn 缓存路径生效。
#    KEEP_DATA=1 复用旧盘（保留 QORCH/cache 里的已校验 tarball，验证免下载复用）。
if [ "$KEEP_DATA" = 1 ] && [ -f "$DATA" ]; then
  echo "keeping existing data disk: $DATA"
else
  rm -f "$DATA"
  qemu-img create -f raw "$DATA" "$DATA_SIZE" >/dev/null
  mformat -F -i "$DATA" -v Ventoy ::
  mmd -i "$DATA" ::/QORCH ::/QORCH/provider ::/QORCH/fonts
  mcopy -s -o -i "$DATA" "$ROOT"/payload/ventoy/QORCH/* ::/QORCH/
  mcopy -o -i "$DATA" "$FONT" ::/QORCH/fonts/
fi

# 4. 目标盘（40G sparse qcow2），FRESH=1 重建
if [ "${FRESH:-0}" = 1 ] || [ ! -f "$TARGET" ]; then
  rm -f "$TARGET"
  qemu-img create -f qcow2 "$TARGET" 40G >/dev/null
fi
[ -f "$WORK/OVMF_VARS.fd" ] || cp /usr/share/edk2/x64/OVMF_VARS.4m.fd "$WORK/OVMF_VARS.fd"

APPEND="archisobasedir=arch archisodevice=/dev/sr0 cow_spacesize=3G console=tty0 console=ttyS0,115200"
APPEND="$APPEND systemd.mount-extra=LABEL=VENTOY:/run/ventoy:vfat"
APPEND="$APPEND systemd.run=/run/ventoy/QORCH/boot.sh"
APPEND="$APPEND systemd.run_success_action=none systemd.run_failure_action=none"
APPEND="$APPEND systemd.mask=systemd-time-wait-sync.service"

# 5. 停掉同名旧 VM：ps 取 comm 精确等于 qemu-system-x86（内核 comm 截断到 15 字符），
#    再核它自己的 cmdline。绝不用 `pgrep -f 'name qorch live'`（会误杀自己的 shell），
#    也别用 `pgrep -x qemu-system-x86_64`（超 15 字符永远匹配不到）。
for p in $(ps -eo pid=,comm= | awk '$2=="qemu-system-x86"{print $1}'); do
  tr '\0' ' ' < "/proc/$p/cmdline" 2>/dev/null | grep -q -- '-name qorch live' && kill "$p" 2>/dev/null || true
done
sleep 1
rm -f "$SERIAL" "$WORK/mon-live.sock" "$WORK/qemu-live.pid"

setsid qemu-system-x86_64 -name "qorch live" \
  -machine q35,accel=kvm -cpu host -smp 6 -m 8192 \
  -drive if=pflash,format=raw,readonly=on,file=/usr/share/edk2/x64/OVMF_CODE.4m.fd \
  -drive if=pflash,format=raw,file="$WORK/OVMF_VARS.fd" \
  -kernel "$K" -initrd "$I" -append "$APPEND" \
  -cdrom "$ISO" \
  -drive file="$DATA",if=virtio,format=raw,cache=writethrough \
  -drive file="$TARGET",if=virtio,format=qcow2,cache=writeback \
  -netdev user,id=n0 -device virtio-net-pci,netdev=n0 \
  -display gtk,window-close=off -vga std -vnc :1 \
  -monitor unix:"$WORK/mon-live.sock",server,nowait \
  -serial "file:$SERIAL" -pidfile "$WORK/qemu-live.pid" \
  >"$WORK/qemu-live.out" 2>&1 < /dev/null &

sleep 3
echo "qemu pid: $(cat "$WORK/qemu-live.pid" 2>/dev/null || echo '?')"
echo "data disk: $DATA ($DATA_SIZE, LABEL=Ventoy, QORCH + 5MB font; keep=$KEEP_DATA)"
echo "target:    $TARGET (vdb)"
echo "serial:    $SERIAL"
