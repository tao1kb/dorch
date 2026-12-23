#!/usr/bin/env bash
# qorch XFCE 真机化测试：qemu 里从官方 archiso 启动，全自动装到 XFCE 桌面。
#
#   ./scripts/run-vm-xfce-test.sh            # 装 + 重启 + 截屏
#   ./scripts/run-vm-xfce-test.sh --keep     # 装完停在 live（排错）
#   FRESH=1 ./scripts/run-vm-xfce-test.sh    # 删掉旧目标盘重来
#
# 引导方式：-cdrom 挂官方 ISO，另用 ISO 里的 vmlinuz/initramfs 直接起内核，
# cmdline 指 archisodevice=/dev/sr0，让 archiso 从光盘找 airootfs.sfs。
# （netboot 的 archiso_http_srv 这条路在 262 内核的 initramfs 上会卡在
#   archiso_pxe_common 的 SIOCGIFFLAGS 轮询，实测不通，所以不用。）
#
# 自动化：archiso 的 .automated_script.sh 在 root 登录后读取 cmdline 的
# script=，把脚本拉下来执行 —— 全程零键盘。
#
# 目标盘是 qemu 的 raw 文件（$WORK/target.raw），不碰宿主任何真实磁盘。
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WORK=${WORK:-/home/arch/qorch-work/vm}
ISO_DIR=${ISO_DIR:-/home/arch/qorch-work/iso}
NB=${NB:-/home/arch/qorch-work/netboot}
PORT=${PORT:-8088}
TARGET="$WORK/target.raw"
DISK_GB=${DISK_GB:-20}
MEM=${MEM:-4096}
KEEP=0
[ "${1:-}" = "--keep" ] && KEEP=1

ISO=$(ls -1 "$ISO_DIR"/archlinux-*-x86_64.iso 2>/dev/null | tail -1)
[ -f "$ISO" ] || { echo "找不到 ISO（$ISO_DIR）"; exit 1; }
mkdir -p "$WORK" "$NB/arch/boot/x86_64" "$NB/auto"

echo "== 1/6 内核与 initramfs（从 ISO 取）=="
for f in vmlinuz-linux initramfs-linux.img; do
  [ -f "$NB/arch/boot/x86_64/$f" ] || bsdtar -xf "$ISO" -C "$NB" "arch/boot/x86_64/$f"
done
ls -lh "$NB/arch/boot/x86_64/" | sed 's/^/  /'

echo "== 2/6 guest 脚本 =="
cp -f "$ROOT/scripts/test/vm-xfce-autoinstall.sh" "$NB/auto/xfce.sh"
chmod 644 "$NB/auto/xfce.sh"
ls -l "$NB/auto/xfce.sh" | sed 's/^/  /'

echo "== 3/6 HTTP（只发脚本）=="
if ! curl -s -o /dev/null "http://127.0.0.1:$PORT/auto/xfce.sh"; then
  python3 -m http.server "$PORT" --bind 0.0.0.0 --directory "$NB" >"$WORK/http.log" 2>&1 &
  sleep 1
fi
curl -s -o /dev/null -w "  http xfce.sh: %{http_code}\n" "http://127.0.0.1:$PORT/auto/xfce.sh"

echo "== 4/6 目标盘（$DISK_GB GiB sparse，$TARGET）=="
if [ "${FRESH:-0}" = 1 ] || [ ! -f "$TARGET" ]; then
  rm -f "$TARGET"; truncate -s "${DISK_GB}G" "$TARGET"; echo "  新建"
else
  echo "  复用（要重装：FRESH=1 或删掉它）"
fi

echo "== 5/6 起 qemu（窗口打开，全程可视）=="
rm -f "$WORK/serial.log" "$WORK/qmp.sock"
qemu-system-x86_64 \
  -machine q35,accel=kvm -cpu host -smp 2 -m "$MEM" \
  -kernel "$NB/arch/boot/x86_64/vmlinuz-linux" \
  -initrd "$NB/arch/boot/x86_64/initramfs-linux.img" \
  -append "archisodevice=/dev/sr0 archisobasedir=arch cms_verify=n loglevel=7 script=http://10.0.2.2:$PORT/auto/xfce.sh console=tty0 console=ttyS0,115200" \
  -cdrom "$ISO" \
  -drive "file=$TARGET,format=raw,if=virtio,cache=unsafe" \
  -netdev user,id=net0 -device virtio-net-pci,netdev=net0 \
  -vga std \
  -qmp "unix:$WORK/qmp.sock,server,nowait" \
  -serial "file:$WORK/serial.log" \
  -display gtk,gl=off >"$WORK/qemu.out" 2>&1 &
QEMU_PID=$!
echo "  qemu pid=$QEMU_PID  serial=$WORK/serial.log"

echo "== 6/6 等 guest 结果（上限 ${INSTALL_TIMEOUT:-2700}s）=="
deadline=$(( $(date +%s) + ${INSTALL_TIMEOUT:-2700} ))
last=""
while [ "$(date +%s)" -lt "$deadline" ]; do
  kill -0 "$QEMU_PID" 2>/dev/null || { echo "  !! qemu 退出"; break; }
  line=$(grep -a "QORCH-AUTOTEST-" "$WORK/serial.log" 2>/dev/null | tail -1 || true)
  if [ -n "${line:-}" ] && [ "$line" != "$last" ]; then echo "  $line"; last="$line"; fi
  case "${line:-}" in
    *FAIL*) echo "  装机失败：$WORK/serial.log"; exit 1 ;;
    *OK*)   echo "  装机完成，等重启"; break ;;
  esac
  sleep 5
done

[ "$KEEP" = 1 ] && { echo "--keep：停在这里"; exit 0; }

echo "== 等桌面并截屏 =="
for i in 1 2 3 4 5 6; do
  sleep 25
  python3 "$ROOT/scripts/test/qmp-shot.py" "$WORK/qmp.sock" "$WORK/shot-$i.ppm" || true
done
ls -l "$WORK"/shot-*.ppm 2>/dev/null | sed 's/^/  /'
echo "qemu 仍在运行 pid=$QEMU_PID（关掉：kill $QEMU_PID）"
