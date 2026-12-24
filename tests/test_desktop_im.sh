#!/bin/bash
# 桌面输入法配置契约：KDE / GNOME / Xfce 各自只写自己需要的环境变量与自启，
# 不把 KDE 的 kwinrc/plasma-localerc 或 X11 的全局 GTK_IM_MODULE 塞给其它桌面。
set -u
R="$(cd "$(dirname "$0")/.." && pwd)"
W="$R/profile/airootfs/usr/local/bin/qorch-wizard"
[ -f "$W" ] || { echo "找不到 qorch-wizard"; exit 1; }

pass=0; fail=0
ck() { pass=$((pass+1)); }
ng() { fail=$((fail+1)); echo "失败: $*"; }

T=$(mktemp -d /tmp/qorch-desktop-im.XXXXXX)
trap 'rm -rf "$T"' EXIT
export QORCH_RUN_DIR="$T/run" QORCH_WIZARD_SOURCE_ONLY=1 HOME="$T/home"
mkdir -p "$QORCH_RUN_DIR" "$HOME"
# shellcheck disable=SC1090
. "$W" >/dev/null 2>&1

mkroot() {
  local root=$1
  mkdir -p "$root/etc" "$root/usr/share/applications"
  printf 'LANG=en_US.UTF-8\nKEEP=1\nGTK_IM_MODULE=fcitx\nQT_IM_MODULE=fcitx\nINPUT_METHOD=fcitx\n' \
    > "$root/etc/environment"
  : > "$root/usr/share/applications/fcitx5-wayland-launcher.desktop"
  : > "$root/usr/share/applications/org.fcitx.Fcitx5.desktop"
  mkdir -p "$root/var/lib/pacman/local/plasma-workspace-6.9.1-2"
  printf '%%NAME%%\nplasma-workspace\n\n%%VERSION%%\n6.9.1-2\n' \
    > "$root/var/lib/pacman/local/plasma-workspace-6.9.1-2/desc"
  mkdir -p "$root/var/lib/pacman/local/gnome-shell-1:51.2-1"
  printf '%%NAME%%\ngnome-shell\n\n%%VERSION%%\n1:51.2-1\n' \
    > "$root/var/lib/pacman/local/gnome-shell-1:51.2-1/desc"
}

run_one() {
  local root=$1 desktop=$2
  BUNDLE_OK=1; BUNDLE_MISSING=()
  configure_desktop_im "$root" /home/arch "$desktop" >"$T/$desktop.out" 2>&1
  [ "$BUNDLE_OK" = 1 ] && ck || ng "$desktop 配置出现必需项失败：$(cat "$T/$desktop.out")"
}

echo "桌面输入法配置契约"

# --- KDE ---
RK="$T/kde"; mkroot "$RK"; run_one "$RK" kde
CFG="$RK/home/arch/.config"
envf="$RK/etc/environment"
grep -qx 'LANG=en_US.UTF-8' "$envf" && grep -qx 'KEEP=1' "$envf" \
  && grep -qx 'XMODIFIERS=@im=fcitx' "$envf" && ck || ng "KDE /etc/environment 未保留原值或缺少 XMODIFIERS"
for v in GTK_IM_MODULE QT_IM_MODULE QT_IM_MODULES INPUT_METHOD; do
  grep -q "^$v=" "$envf" && ng "KDE /etc/environment 仍含 $v" || ck
done
grep -qx '\[Wayland\]' "$CFG/kwinrc" \
  && grep -qxF 'InputMethod[$e]=/usr/share/applications/fcitx5-wayland-launcher.desktop' "$CFG/kwinrc" \
  && grep -qx 'VirtualKeyboardEnabled=true' "$CFG/kwinrc" && ck || ng "KDE kwinrc 格式不对：$(cat "$CFG/kwinrc" 2>/dev/null)"
grep -q '^LANG=zh_CN.UTF-8$' "$CFG/plasma-localerc" \
  && grep -q '^LANGUAGE=zh_CN:en_US$' "$CFG/plasma-localerc" && ck || ng "KDE plasma-localerc 缺失/内容不对"
grep -qx 'Hidden=true' "$CFG/autostart/org.fcitx.Fcitx5.desktop" \
  && grep -qx 'X-GNOME-Autostart-enabled=false' "$CFG/autostart/org.fcitx.Fcitx5.desktop" \
  && ck || ng "KDE 未隐藏用户级 fcitx5 自启（会与 KWin 重复拉起）"
[ -f "$CFG/autostart/org.kde.plasma-welcome.desktop" ] && ck || ng "KDE 未隐藏 plasma-welcome"
grep -qx '\[General\]' "$CFG/plasma-welcomerc" \
  && grep -qx 'LastSeenVersion=6.9.1' "$CFG/plasma-welcomerc" && ck || ng "KDE plasma-welcomerc LastSeenVersion 不对：$(cat "$CFG/plasma-welcomerc" 2>/dev/null)"
grep -q '^DefaultIM=pinyin$' "$CFG/fcitx5/profile" && ck || ng "fcitx5 profile 缺默认拼音"
grep -qx 'FirstRun=False' "$CFG/fcitx5/conf/pinyin.conf" && ck || ng "fcitx5 拼音未关闭首次云拼音提示"
[ ! -e "$RK/etc/dconf" ] && [ ! -e "$CFG/fcitx5/conf/notifications.conf" ] \
  && ck || ng "KDE 目标盘混入 GNOME dconf/通知配置"

# --- GNOME ---
RG="$T/gnome"; mkroot "$RG"; run_one "$RG" gnome
CFG="$RG/home/arch/.config"; envf="$RG/etc/environment"
grep -qx 'XMODIFIERS=@im=fcitx' "$envf" && grep -qx 'QT_IM_MODULE=fcitx' "$envf" \
  && grep -qx 'QT_IM_MODULES=wayland;fcitx' "$envf" && ck || ng "GNOME 环境变量不完整"
for v in GTK_IM_MODULE INPUT_METHOD; do
  grep -q "^$v=" "$envf" && ng "GNOME /etc/environment 不应有全局 $v" || ck
done
grep -qx 'Hidden=false' "$CFG/autostart/org.fcitx.Fcitx5.desktop" \
  && grep -qx 'X-GNOME-Autostart-enabled=true' "$CFG/autostart/org.fcitx.Fcitx5.desktop" \
  && grep -qx 'Exec=/usr/bin/fcitx5' "$CFG/autostart/org.fcitx.Fcitx5.desktop" \
  && ck || ng "GNOME fcitx5 自启未打开"
[ ! -e "$CFG/kwinrc" ] && [ ! -e "$CFG/plasma-localerc" ] \
  && [ ! -e "$CFG/autostart/org.kde.plasma-welcome.desktop" ] && ck || ng "GNOME 目标盘混入 KDE 配置"
grep -q '^DefaultIM=pinyin$' "$CFG/fcitx5/profile" && ck || ng "GNOME fcitx5 profile 缺默认拼音"
grep -qx 'FirstRun=False' "$CFG/fcitx5/conf/pinyin.conf" && ck || ng "GNOME fcitx5 拼音未关闭首次云拼音提示"
grep -qx 'user-db:user' "$RG/etc/dconf/profile/user" \
  && grep -qx 'system-db:local' "$RG/etc/dconf/profile/user" \
  && ck || ng "GNOME dconf profile 不对：$(cat "$RG/etc/dconf/profile/user" 2>/dev/null)"
grep -qx '\[org/gnome/shell\]' "$RG/etc/dconf/db/local.d/00-qorch" \
  && grep -qx "welcome-dialog-last-shown-version='51.2'" "$RG/etc/dconf/db/local.d/00-qorch" \
  && ck || ng "GNOME 系统 dconf 未写欢迎导览版本：$(cat "$RG/etc/dconf/db/local.d/00-qorch" 2>/dev/null)"
grep -qx '\[HiddenNotifications\]' "$CFG/fcitx5/conf/notifications.conf" \
  && grep -qx '0=wayland-diagnose-gnome' "$CFG/fcitx5/conf/notifications.conf" \
  && ck || ng "GNOME fcitx5 通知配置不对：$(cat "$CFG/fcitx5/conf/notifications.conf" 2>/dev/null)"

# --- Xfce ---
RX="$T/xfce"; mkroot "$RX"; run_one "$RX" xfce
CFG="$RX/home/arch/.config"; envf="$RX/etc/environment"
grep -qx 'GTK_IM_MODULE=fcitx' "$envf" && grep -qx 'QT_IM_MODULE=fcitx' "$envf" \
  && grep -qx 'XMODIFIERS=@im=fcitx' "$envf" && grep -qx 'INPUT_METHOD=fcitx' "$envf" \
  && ck || ng "Xfce X11 环境变量不完整"
grep -q '^QT_IM_MODULES=' "$envf" && ng "Xfce 不应写 QT_IM_MODULES" || ck
grep -qx 'Hidden=false' "$CFG/autostart/org.fcitx.Fcitx5.desktop" \
  && grep -qx 'X-GNOME-Autostart-enabled=true' "$CFG/autostart/org.fcitx.Fcitx5.desktop" \
  && ck || ng "Xfce fcitx5 自启未打开"
[ ! -e "$CFG/kwinrc" ] && [ ! -e "$CFG/plasma-localerc" ] \
  && [ ! -e "$CFG/autostart/org.kde.plasma-welcome.desktop" ] && ck || ng "Xfce 目标盘混入 KDE 配置"
[ ! -e "$RX/etc/dconf" ] && [ ! -e "$CFG/fcitx5/conf/notifications.conf" ] \
  && ck || ng "Xfce 目标盘混入 GNOME dconf/通知配置"
grep -qx 'FirstRun=False' "$CFG/fcitx5/conf/pinyin.conf" && ck || ng "Xfce fcitx5 拼音未关闭首次云拼音提示"

# --- KDE 回退：没有 wayland launcher 时用 org.fcitx.Fcitx5.desktop ---
RF="$T/kde-fallback"; mkroot "$RF"
rm -f "$RF/usr/share/applications/fcitx5-wayland-launcher.desktop"
run_one "$RF" kde
grep -qxF 'InputMethod[$e]=/usr/share/applications/org.fcitx.Fcitx5.desktop' \
  "$RF/home/arch/.config/kwinrc" && ck || ng "KDE 缺少 launcher 时未回退"

# --- KDE 失败闭口：两个 desktop 文件都没有时记 last-error ---
RM="$T/kde-missing"; mkroot "$RM"
rm -f "$RM/usr/share/applications/fcitx5-wayland-launcher.desktop" \
      "$RM/usr/share/applications/org.fcitx.Fcitx5.desktop"
BUNDLE_OK=1; BUNDLE_MISSING=(); : > "$QORCH_RUN_DIR/last-error.txt"
configure_desktop_im "$RM" /home/arch kde >/dev/null 2>&1
[ "$BUNDLE_OK" = 0 ] && ck || ng "KDE 缺 fcitx5 desktop 时未置 BUNDLE_OK=0"
grep -q 'bundle-missing kwinrc' "$QORCH_RUN_DIR/last-error.txt" && ck || ng "KDE 缺 fcitx5 desktop 时未记 last-error"

printf '桌面输入法配置单测：%d 通过，%d 失败\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
