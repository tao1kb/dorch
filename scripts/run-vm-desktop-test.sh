#!/usr/bin/env bash
# qorch KDE / GNOME desktop path VM validation.
#
#   ./scripts/run-vm-desktop-test.sh kde
#   ./scripts/run-vm-desktop-test.sh gnome
#   ./scripts/run-vm-desktop-test.sh kde --no-install   # reuse target + OVMF vars
#   ./scripts/run-vm-desktop-test.sh kde --keep         # leave cold-boot VM running
#
# Install stage: archiso live (same ISO/kernel/script= flow as the Xfce test)
#   with fresh OVMF vars, installs a real target disk, runs the real
#   qorch-wizard configure_desktop_im() in the target chroot, powers off.
# Cold boot stage: same OVMF vars + target disk ONLY (no -kernel, no ISO, no
#   Ventoy data disk), waits for the desktop autostart report on ttyS0 and
#   captures QMP screenshots.
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WORK=${WORK:-/home/arch/qorch-work/vm-desktop}
ISO_DIR=${ISO_DIR:-/home/arch/qorch-work/iso}
PORT=${PORT:-8089}
MEM=${MEM:-6144}
CPUS=${CPUS:-4}
DISK_GB=${DISK_GB:-20}
CODE=${CODE:-/usr/share/edk2/x64/OVMF_CODE.4m.fd}
VARS_TMPL=${VARS_TMPL:-/usr/share/edk2/x64/OVMF_VARS.4m.fd}
INSTALL_TIMEOUT=${INSTALL_TIMEOUT:-3600}
COLD_TIMEOUT=${COLD_TIMEOUT:-420}
REPORT_TIMEOUT=${REPORT_TIMEOUT:-240}

DESKTOP=${1:-}
shift 2>/dev/null || true
case "$DESKTOP" in
  kde|gnome) : ;;
  *) echo "用法: $0 <kde|gnome> [--fresh] [--no-install] [--keep]" >&2; exit 2 ;;
esac
FRESH=0
NO_INSTALL=0
KEEP=0
while [ $# -gt 0 ]; do
  case "$1" in
    --fresh) FRESH=1 ;;
    --no-install) NO_INSTALL=1 ;;
    --keep) KEEP=1 ;;
    *) echo "未知参数: $1" >&2; exit 2 ;;
  esac
  shift
done

ISO=$(ls -1 "$ISO_DIR"/archlinux-*-x86_64.iso 2>/dev/null | tail -1)
[ -f "$ISO" ] || { echo "找不到 ISO（$ISO_DIR）" >&2; exit 1; }
[ -f "$CODE" ] && [ -f "$VARS_TMPL" ] || { echo "找不到 OVMF（$CODE / $VARS_TMPL）" >&2; exit 1; }
mkdir -p "$WORK/http/auto" "$WORK/boot"

TARGET="$WORK/target-$DESKTOP.raw"
VARS="$WORK/OVMF_VARS-$DESKTOP.fd"
KEY="$WORK/id_ed25519"
INSTALL_SERIAL="$WORK/serial-install-$DESKTOP.log"
COLD_SERIAL="$WORK/serial-cold-$DESKTOP.log"
QMP_SOCK="$WORK/qmp-$DESKTOP.sock"
SSH_PORT=2222
[ "$DESKTOP" = gnome ] && SSH_PORT=2223

echo "== 1/5 准备内核 / HTTP / 辅助文件（$DESKTOP）=="
for f in vmlinuz-linux initramfs-linux.img; do
  [ -f "$WORK/boot/arch/boot/x86_64/$f" ] || \
    bsdtar -xf "$ISO" -C "$WORK/boot" "arch/boot/x86_64/$f"
done
cp -f "$ROOT/scripts/test/vm-desktop-autoinstall.sh" "$WORK/http/auto/desktop.sh"
cp -f "$ROOT/profile/airootfs/usr/local/bin/qorch-wizard" "$WORK/http/auto/qorch-wizard"
cp -f "$ROOT/scripts/test/vm-desktop-report.sh" "$WORK/http/auto/qorch-test-report.sh"
chmod 644 "$WORK/http/auto/desktop.sh" "$WORK/http/auto/qorch-wizard" "$WORK/http/auto/qorch-test-report.sh"
[ -f "$KEY" ] || ssh-keygen -q -t ed25519 -N '' -f "$KEY"
cp -f "$KEY.pub" "$WORK/http/auto/qorch-test-key.pub"
chmod 644 "$WORK/http/auto/qorch-test-key.pub"
if ! curl -fsS -o /dev/null "http://127.0.0.1:$PORT/auto/desktop.sh"; then
  if [ -f "$WORK/http.pid" ] && kill -0 "$(cat "$WORK/http.pid")" 2>/dev/null; then
    :
  else
    python3 -m http.server "$PORT" --bind 0.0.0.0 --directory "$WORK/http" \
      >"$WORK/http.log" 2>&1 &
    echo $! > "$WORK/http.pid"
    sleep 1
  fi
fi
curl -fsS -o /dev/null "http://127.0.0.1:$PORT/auto/qorch-wizard" || {
  echo "HTTP 服务不可用（port $PORT）" >&2; exit 1;
}
echo "  ISO: $ISO"
echo "  target: $TARGET ($DISK_GB GiB sparse)"
echo "  OVMF vars: $VARS（安装与冷启动复用同一份）"

wait_qemu_gone() {
  local pid=$1 i
  for i in $(seq 1 30); do
    kill -0 "$pid" 2>/dev/null || return 0
    sleep 1
  done
  kill "$pid" 2>/dev/null || true
  for i in $(seq 1 10); do kill -0 "$pid" 2>/dev/null || return 0; sleep 1; done
  kill -9 "$pid" 2>/dev/null || true
}

if [ "$NO_INSTALL" = 0 ]; then
  echo "== 2/5 安装阶段（archiso + OVMF vars，上限 ${INSTALL_TIMEOUT}s）=="
  if [ "$FRESH" = 1 ] || [ ! -f "$TARGET" ]; then
    rm -f "$TARGET"
    truncate -s "${DISK_GB}G" "$TARGET"
    echo "  新建目标盘"
  else
    echo "  复用目标盘（重装用 --fresh）"
  fi
  cp -f "$VARS_TMPL" "$VARS"
  rm -f "$INSTALL_SERIAL" "$WORK/qemu-install.out" "$WORK/qemu-install.pid"
  qemu-system-x86_64 -name "qorch-desktop-$DESKTOP-install" \
    -machine q35,accel=kvm -cpu host -smp "$CPUS" -m "$MEM" \
    -drive if=pflash,format=raw,readonly=on,file="$CODE" \
    -drive if=pflash,format=raw,file="$VARS" \
    -kernel "$WORK/boot/arch/boot/x86_64/vmlinuz-linux" \
    -initrd "$WORK/boot/arch/boot/x86_64/initramfs-linux.img" \
    -append "archisodevice=/dev/sr0 archisobasedir=arch cow_spacesize=3G script=http://10.0.2.2:$PORT/auto/desktop.sh qorch_desktop=$DESKTOP qorch_http_port=$PORT console=tty0 console=ttyS0,115200" \
    -cdrom "$ISO" \
    -drive "file=$TARGET,format=raw,if=virtio,cache=writeback" \
    -netdev user,id=net0 -device virtio-net-pci,netdev=net0 \
    -vga std -display none \
    -serial "file:$INSTALL_SERIAL" \
    -pidfile "$WORK/qemu-install.pid" \
    >"$WORK/qemu-install.out" 2>&1 &
  QEMU_PID=$!
  echo "  qemu install pid=$QEMU_PID serial=$INSTALL_SERIAL"
  deadline=$(( $(date +%s) + INSTALL_TIMEOUT ))
  ok=0
  last_line=""
  while [ "$(date +%s)" -lt "$deadline" ]; do
    if ! kill -0 "$QEMU_PID" 2>/dev/null; then
      wait "$QEMU_PID" 2>/dev/null || true
      line=$(grep -a "QORCH-DESKTOP-AUTOTEST-" "$INSTALL_SERIAL" 2>/dev/null | tail -1 || true)
      if [ -n "${line:-}" ] && [ "$line" != "$last_line" ]; then
        echo "  $line"
        last_line="$line"
      fi
      case "${line:-}" in
        *OK*)   ok=1 ;;
        *FAIL*) echo "  安装失败：$INSTALL_SERIAL" ;;
        *)      echo "  !! qemu 安装阶段提前退出" ;;
      esac
      break
    fi
    line=$(grep -a "QORCH-DESKTOP-AUTOTEST-" "$INSTALL_SERIAL" 2>/dev/null | tail -1 || true)
    if [ -n "${line:-}" ] && [ "$line" != "$last_line" ]; then
      echo "  $line"
      last_line="$line"
    fi
    case "${line:-}" in
      *FAIL*) echo "  安装失败：$INSTALL_SERIAL"; break ;;
      *OK*)   ok=1; break ;;
    esac
    sleep 2
  done
  if [ "$ok" = 1 ]; then
    echo "  安装完成，等待 guest 关机"
    wait_qemu_gone "$QEMU_PID"
    wait "$QEMU_PID" 2>/dev/null || true
  else
    [ -f "$INSTALL_SERIAL" ] && tail -40 "$INSTALL_SERIAL"
    kill "$QEMU_PID" 2>/dev/null || true
    wait_qemu_gone "$QEMU_PID"
    wait "$QEMU_PID" 2>/dev/null || true
    echo "安装阶段失败，详见 $INSTALL_SERIAL" >&2
    exit 1
  fi
else
  echo "== 2/5 跳过安装（--no-install）=="
  [ -f "$TARGET" ] && [ -f "$VARS" ] || { echo "缺 $TARGET 或 $VARS" >&2; exit 1; }
fi

echo "== 3/5 冷启动阶段（同一份 OVMF vars + 仅目标盘）=="
rm -f "$COLD_SERIAL" "$QMP_SOCK" "$WORK/qemu-cold.out" "$WORK/qemu-cold.pid"
rm -f "$WORK/$DESKTOP"-*.ppm "$WORK/$DESKTOP"-*.png "$WORK/$DESKTOP-report.txt"
rm -f "$WORK/$DESKTOP-serial-cold.log"
qemu-system-x86_64 -name "qorch-desktop-$DESKTOP-cold" \
  -machine q35,accel=kvm -cpu host -smp "$CPUS" -m "$MEM" \
  -drive if=pflash,format=raw,readonly=on,file="$CODE" \
  -drive if=pflash,format=raw,file="$VARS" \
  -drive "file=$TARGET,format=raw,if=virtio,cache=writeback" \
  -netdev user,id=net0,hostfwd=tcp:127.0.0.1:$SSH_PORT-:22 \
  -device virtio-net-pci,netdev=net0 \
  -vga std -display none \
  -serial "file:$COLD_SERIAL" \
  -qmp "unix:$QMP_SOCK,server=on,wait=off" \
  -pidfile "$WORK/qemu-cold.pid" \
  >"$WORK/qemu-cold.out" 2>&1 &
COLD_PID=$!
echo "  qemu cold pid=$COLD_PID serial=$COLD_SERIAL ssh=127.0.0.1:$SSH_PORT"
for _ in $(seq 1 50); do [ -S "$QMP_SOCK" ] && break; sleep 0.2; done

echo "== 4/5 等桌面与报告（冷启动上限 ${COLD_TIMEOUT}s）=="
wait_marker() {
  local marker=$1 limit=$2 start now
  start=$(date +%s)
  while :; do
    grep -aq "$marker" "$COLD_SERIAL" 2>/dev/null && return 0
    kill -0 "$COLD_PID" 2>/dev/null || { echo "  !! 冷启动 qemu 退出"; return 1; }
    now=$(date +%s)
    [ $((now - start)) -lt "$limit" ] || return 1
    sleep 2
  done
}
if wait_marker "QORCH-DESKTOP-READY" "$COLD_TIMEOUT"; then
  echo "  桌面就绪 marker 已出现"
  line=$(grep -a "QORCH-DESKTOP-READY" "$COLD_SERIAL" | tail -1)
  echo "  $line"
  sleep 3
  python3 "$ROOT/scripts/test/qmp-shot.py" "$QMP_SOCK" "$WORK/$DESKTOP-1.ppm" || true
else
  echo "  !! 未等到桌面就绪 marker"
fi
if wait_marker "QORCH-REPORT-END" "$REPORT_TIMEOUT"; then
  echo "  诊断报告已输出"
  sleep 2
  python3 "$ROOT/scripts/test/qmp-shot.py" "$QMP_SOCK" "$WORK/$DESKTOP-2.ppm" || true
else
  echo "  !! 未等到 QORCH-REPORT-END（上限 ${REPORT_TIMEOUT}s）"
fi
cp -f "$COLD_SERIAL" "$WORK/$DESKTOP-serial-cold.log" 2>/dev/null || true

# Optional: grab the saved report via SSH while the VM is still alive.
ssh_opts=(-i "$KEY" -p "$SSH_PORT" -o BatchMode=yes -o StrictHostKeyChecking=no
          -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR -o ConnectTimeout=5)
for _ in $(seq 1 30); do
  ssh "${ssh_opts[@]}" arch@127.0.0.1 true >/dev/null 2>&1 && break
  sleep 2
done
ssh "${ssh_opts[@]}" arch@127.0.0.1 'cat ~/qorch-desktop-report.txt' \
  >"$WORK/$DESKTOP-report.txt" 2>/dev/null || true
if [ ! -s "$WORK/$DESKTOP-report.txt" ]; then
  # Fallback: extract from serial log between markers.
  sed -n '/QORCH-REPORT-BEGIN/,/QORCH-REPORT-END/p' "$COLD_SERIAL" >"$WORK/$DESKTOP-report.txt" 2>/dev/null || true
fi

echo "== 5/5 判定 =="
fails=0
check() {
  local name=$1; shift
  if "$@"; then echo "  PASS $name"; else echo "  FAIL $name"; fails=$((fails+1)); fi
}
check_contains() { grep -aqF "$2" "$1"; }
check_absent() { ! grep -aqE "$2" "$1"; }
report_file="$WORK/$DESKTOP-report.txt"
check_env_has() {
  awk -v line="$1" '/^### \/etc\/environment$/{f=1;next} f&&/^### /{exit} f&&$0==line{ok=1} END{exit !ok}' "$report_file"
}
check_env_absent() {
  ! awk -v pat="$1" '/^### \/etc\/environment$/{f=1;next} f&&/^### /{exit} f&&$0~pat{ok=1} END{exit !ok}' "$report_file"
}
check_section_has() {
  awk -v h="### $1" -v pat="$2" '$0==h{f=1;next} f&&/^### /{exit} f&&$0~pat{ok=1} END{exit !ok}' "$report_file"
}
check_section_absent() {
  ! awk -v h="### $1" -v pat="$2" '$0==h{f=1;next} f&&/^### /{exit} f&&$0~pat{ok=1} END{exit !ok}' "$report_file"
}
check "安装阶段 OK" grep -aqF "QORCH-DESKTOP-AUTOTEST-OK" "$INSTALL_SERIAL"
check "冷启动桌面就绪 marker" grep -aqF "QORCH-DESKTOP-READY desktop=$DESKTOP found=1" "$COLD_SERIAL"
check "报告完整" grep -aqF "QORCH-REPORT-END desktop=$DESKTOP" "$report_file"
check "Wayland 会话" grep -aqF "XDG_SESSION_TYPE=wayland" "$report_file"
check "中文 locale" grep -aqF "LANG=zh_CN.UTF-8" "$report_file"
check ".local/share 属主 1000:1000" grep -aqE '^1000:1000 [0-9]+ /home/arch/\.local/share$' "$report_file"
check "fcitx5 remote 可切换拼音" grep -aqF "switch_pinyin_rc=0" "$report_file"
check "fcitx5 remote 可激活输入法" grep -aqF "activate_rc=0" "$report_file"
check "无 fcitx Wayland 诊断通知" grep -aqE '^notify_wayland_diag_lines: 0$' "$report_file"
check "无 fcitx 启用云拼音通知" grep -aqE '^notify_cloudpinyin_lines: 0$' "$report_file"
check "fcitx 拼音 FirstRun 已关闭" check_section_has "/home/arch/.config/fcitx5/conf/pinyin.conf" '^FirstRun=False$'
if [ "$DESKTOP" = kde ]; then
  check "KDE SDDM 已启用" grep -aqE '^systemd_enabled: sddm=enabled' "$report_file"
  check "KDE display-manager 指向 sddm" grep -aqE '^display_manager_link: .*/sddm\.service$' "$report_file"
  check "KDE SDDM 服务活动" grep -aqE '^display_manager: .*sddm=active' "$report_file"
  check "KDE 会话进程" grep -aqE '^[[:space:]]*[0-9]+[[:space:]]+[0-9]+[[:space:]]+arch[[:space:]]+(plasmashell|kwin_wayland)[[:space:]]' "$report_file"
  check "KDE fcitx5 进程运行" grep -aqE '^[[:space:]]*[0-9]+[[:space:]]+[0-9]+[[:space:]]+arch[[:space:]]+fcitx5[[:space:]]' "$report_file"
  check "KDE KWin 拉起 fcitx5 Wayland launcher" grep -aqE '^[[:space:]]*[0-9]+[[:space:]]+[0-9]+[[:space:]]+arch[[:space:]]+fcitx5-wayland-' "$report_file"
  check "kwinrc 指向 fcitx5 Wayland launcher" grep -aqF "InputMethod[\$e]=/usr/share/applications/fcitx5-wayland-launcher.desktop" "$report_file"
  check "KDE /etc/environment 只有 XMODIFIERS" check_env_has "XMODIFIERS=@im=fcitx"
  check "KDE /etc/environment 无 GTK/QT_IM_MODULE" check_env_absent '^(GTK_IM_MODULE|QT_IM_MODULE|QT_IM_MODULES|INPUT_METHOD)='
  check "KDE 会话 IM 环境干净" grep -aqF "im_env: GTK_IM_MODULE=<unset> QT_IM_MODULE=<unset> QT_IM_MODULES=<unset> XMODIFIERS=@im=fcitx INPUT_METHOD=<unset>" "$report_file"
  check "KDE plasma-welcomerc 已写 LastSeenVersion" grep -aqE '^LastSeenVersion=[0-9]+(\.[0-9]+)*$' "$report_file"
  check "KDE 欢迎中心自启隐藏" check_section_has "/home/arch/.config/autostart/org.kde.plasma-welcome.desktop" '^Hidden=true$'
  check "KDE 无欢迎中心进程" check_absent "$report_file" '^[[:space:]]*[0-9]+[[:space:]]+[0-9]+[[:space:]]+arch[[:space:]]+plasma-welcome[[:space:]]'
  check "KDE 无欢迎中心拉起日志" check_absent "$report_file" "Launching Welcome Center with no last seen version"
  check "KDE ksecretd 进程存活" grep -aqE '^[[:space:]]*[0-9]+[[:space:]]+[0-9]+[[:space:]]+arch[[:space:]]+ksecretd[[:space:]]' "$report_file"
  check "KDE 无 ksecretd 目录权限错误" check_absent "$report_file" "ksecretd: Cannot create wallet save location|pam_kwallet5: Couldn.t create directory"
  check "KDE 无 fcitx Wayland 弹窗/错误" check_absent "$report_file" "Wayland 诊断|fcitx5-wayland-launcher.*(failed|error)|Failed to create input context"
  check "KDE 无 fcitx 配置弹窗进程" check_absent "$report_file" '^[[:space:]]*[0-9]+[[:space:]]+[0-9]+[[:space:]]+arch[[:space:]]+fcitx5-configtool[[:space:]]'
else
  check "GNOME 会话进程" grep -aqE '^[[:space:]]*[0-9]+[[:space:]]+[0-9]+[[:space:]]+arch[[:space:]]+gnome-shell[[:space:]]' "$report_file"
  check "GNOME 会话为 GNOME/Wayland" grep -aqF "XDG_CURRENT_DESKTOP=GNOME" "$report_file"
  check "GNOME fcitx5 进程运行" grep -aqE '^[[:space:]]*[0-9]+[[:space:]]+[0-9]+[[:space:]]+arch[[:space:]]+fcitx5[[:space:]]' "$report_file"
  check "GNOME GDM 包已安装" grep -aqE '^gdm [0-9]' "$report_file"
  check "GNOME 未安装 LightDM" bash -c '! grep -aqE "^lightdm(-gtk-greeter)? [[:alnum:]]" "$1"' _ "$report_file"
  check "GNOME GDM 已启用" grep -aqE '^systemd_enabled: .*gdm=enabled' "$report_file"
  check "GNOME GDM 活动" grep -aqE '^display_manager: .*gdm=active.*display-manager=active$' "$report_file"
  check "GNOME display-manager 指向 gdm" grep -aqE '^display_manager_link: .*/gdm\.service$' "$report_file"
  check "GNOME GDM 进程运行" grep -aqE '^[[:space:]]*[0-9]+[[:space:]]+[0-9]+[[:space:]]+root[[:space:]]+gdm[[:space:]]' "$report_file"
  check "GNOME GDM 自动登录配置" check_section_has "/etc/gdm/custom.conf" '^AutomaticLogin=arch$'
  check "GNOME GDM 自动登录启用" check_section_has "/etc/gdm/custom.conf" '^AutomaticLoginEnable=true$'
  check "GNOME dconf profile user-db" check_section_has "/etc/dconf/profile/user" '^user-db:user$'
  check "GNOME dconf profile system-db" check_section_has "/etc/dconf/profile/user" '^system-db:local$'
  check "GNOME dconf 系统键写入" check_section_has "/etc/dconf/db/local.d/00-qorch" '^welcome-dialog-last-shown-version=.+$'
  check "GNOME dconf 数据库已编译" grep -aqE '^dconf_local_db: [1-9][0-9]* bytes$' "$report_file"
  check "GNOME dconf 数据库含欢迎键" grep -aqE '^dconf_local_key_hits:[[:space:]]*[1-9][0-9]*$' "$report_file"
  check "GNOME 欢迎对话框已标记看过" grep -aqE "^welcome_dialog_last_shown_version: '[0-9]+(\.[0-9]+)*'$" "$report_file"
  check "GNOME 未弹出 Tour" check_absent "$report_file" '^[[:space:]]*[0-9]+[[:space:]]+[0-9]+[[:space:]]+arch[[:space:]]+gnome-tour[[:space:]]'
  check "GNOME 无锁屏警告文件" grep -aqF "lock_warning_shown_file: absent" "$report_file"
  check "GNOME 无锁屏警告日志" check_absent "$report_file" "Screen Lock disabled|Screen Locking requires the GNOME display manager"
  check "GNOME /etc/environment 有 XMODIFIERS" check_env_has "XMODIFIERS=@im=fcitx"
  check "GNOME /etc/environment 有 QT_IM_MODULE" check_env_has "QT_IM_MODULE=fcitx"
  check "GNOME /etc/environment 有 QT_IM_MODULES" check_env_has "QT_IM_MODULES=wayland;fcitx"
  check "GNOME /etc/environment 不设 GTK_IM_MODULE" check_env_absent '^GTK_IM_MODULE='
  check "GNOME fcitx5 自启启用" check_section_has "/home/arch/.config/autostart/org.fcitx.Fcitx5.desktop" '^X-GNOME-Autostart-enabled=true$'
  check "GNOME fcitx5 自启未隐藏" check_section_absent "/home/arch/.config/autostart/org.fcitx.Fcitx5.desktop" '^Hidden=true$'
  check "GNOME 隐藏 fcitx Wayland 诊断通知" check_section_has "/home/arch/.config/fcitx5/conf/notifications.conf" '^0=wayland-diagnose-gnome$'
  check "GNOME 会话 IM 环境有 XMODIFIERS" grep -aqE '^im_env: .*XMODIFIERS=@im=fcitx' "$report_file"
  check "GNOME 会话 IM 环境有 QT_IM_MODULE" grep -aqE '^im_env: .*QT_IM_MODULE=fcitx' "$report_file"
  check "GNOME 会话 IM 环境有 QT_IM_MODULES" grep -aqE '^im_env: .*QT_IM_MODULES=wayland;fcitx' "$report_file"
  check "GNOME 会话 IM 环境无 GTK_IM_MODULE" grep -aqE '^im_env: GTK_IM_MODULE=<unset>' "$report_file"
  check "GNOME 无 kwinrc/plasma-localerc" check_absent "$report_file" '^### /home/arch/\.config/(kwinrc|plasma-localerc)$'
fi
[ -s "$WORK/$DESKTOP-1.png" ] || { echo "  FAIL 缺少桌面截图 $WORK/$DESKTOP-1.png"; fails=$((fails+1)); }

echo "  serial: $COLD_SERIAL"
echo "  report: $WORK/$DESKTOP-report.txt"
ls -l "$WORK/$DESKTOP"-*.png 2>/dev/null | sed 's/^/  shot: /'
if [ "$fails" -eq 0 ]; then
  echo "结果: PASS（$DESKTOP）"
else
  echo "结果: FAIL（$DESKTOP，$fails 项）"
fi

if [ "$KEEP" = 1 ]; then
  echo "--keep：冷启动 VM 仍在运行 pid=$COLD_PID ssh -i $KEY -p $SSH_PORT arch@127.0.0.1"
else
  python3 - "$QMP_SOCK" <<'PY' >/dev/null 2>&1 || true
import json, socket, sys
s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
s.settimeout(5)
s.connect(sys.argv[1])
f = s.makefile("rwb")
f.readline()
for cmd in ("qmp_capabilities", "quit"):
    f.write((json.dumps({"execute": cmd}) + "\n").encode())
    f.flush()
    try:
        f.readline()
    except Exception:
        break
PY
  wait_qemu_gone "$COLD_PID"
  wait "$COLD_PID" 2>/dev/null || true
fi
[ "$fails" -eq 0 ]
