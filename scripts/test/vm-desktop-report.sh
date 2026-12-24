#!/bin/bash
# qorch desktop VM harness: user-session diagnostic report.
# Runs from ~/.config/autostart inside the installed target, prints an ASCII
# report to /dev/ttyS0 and saves a copy in the user's home directory.
set -uo pipefail

desktop=${1:-}
[ "$desktop" = kde ] || [ "$desktop" = gnome ] || desktop=unknown
uid=$(id -u)
serial_out() {
  sudo -n sh -c "cat > /dev/ttyS0" <<<"$1" 2>/dev/null || true
}

case "$desktop" in
  kde)   shell_proc=plasmashell ;;
  gnome) shell_proc=gnome-shell ;;
  *)     shell_proc=false ;;
esac

notif_log=/tmp/qorch-notify-monitor.log
notif_mon_pid=""
if command -v dbus-monitor >/dev/null 2>&1; then
  dbus-monitor --session "eavesdrop=true,type=method_call,interface=org.freedesktop.Notifications,member=Notify" \
    >"$notif_log" 2>&1 &
  notif_mon_pid=$!
fi

found=0
for _ in $(seq 1 150); do
  if pgrep -u "$uid" -x "$shell_proc" >/dev/null 2>&1; then found=1; break; fi
  sleep 2
done
sleep 18
if [ -n "$notif_mon_pid" ]; then
  kill "$notif_mon_pid" 2>/dev/null || true
  wait "$notif_mon_pid" 2>/dev/null || true
fi
serial_out "QORCH-DESKTOP-READY desktop=$desktop found=$found"

report=/tmp/qorch-desktop-report.txt
saved="$HOME/qorch-desktop-report.txt"
{
  echo "QORCH-REPORT-BEGIN desktop=$desktop"
  echo "date: $(date -Is)"
  echo "id: $(id)"
  echo "hostname: $(uname -n)"
  echo "uptime: $(uptime -p)"
  echo "session: XDG_SESSION_TYPE=${XDG_SESSION_TYPE-<unset>} XDG_CURRENT_DESKTOP=${XDG_CURRENT_DESKTOP-<unset>} DESKTOP_SESSION=${DESKTOP_SESSION-<unset>} XDG_SESSION_DESKTOP=${XDG_SESSION_DESKTOP-<unset>} WAYLAND_DISPLAY=${WAYLAND_DISPLAY-<unset>} DISPLAY=${DISPLAY-<unset>}"
  echo "locale: LANG=${LANG-<unset>} LC_ALL=${LC_ALL-<unset>} LC_MESSAGES=${LC_MESSAGES-<unset>}"
  echo "im_env: GTK_IM_MODULE=${GTK_IM_MODULE-<unset>} QT_IM_MODULE=${QT_IM_MODULE-<unset>} QT_IM_MODULES=${QT_IM_MODULES-<unset>} XMODIFIERS=${XMODIFIERS-<unset>} INPUT_METHOD=${INPUT_METHOD-<unset>}"
  echo "--- service manager"
  echo "systemd_user: $(systemctl --user is-system-running 2>&1 || true)"
  systemctl --user --failed --no-pager 2>&1 || true
  echo "systemd_enabled: sddm=$(systemctl is-enabled sddm 2>&1 || true) plasmalogin=$(systemctl is-enabled plasmalogin 2>&1 || true) lightdm=$(systemctl is-enabled lightdm 2>&1 || true) gdm=$(systemctl is-enabled gdm 2>&1 || true)"
  echo "display_manager: sddm=$(systemctl is-active sddm 2>&1 || true) lightdm=$(systemctl is-active lightdm 2>&1 || true) gdm=$(systemctl is-active gdm 2>&1 || true) display-manager=$(systemctl is-active display-manager 2>&1 || true)"
  dm_link=$(readlink -f /etc/systemd/system/display-manager.service 2>/dev/null || true)
  echo "display_manager_link: ${dm_link:-MISSING}"
  echo "--- processes"
  ps -eo pid,ppid,user,comm,args | grep -E 'plasmashell|ksmserver|kwin_wayland|kwin_x11|gnome-shell|mutter|gnome-session|gnome-tour|gdm|fcitx5|ibus-daemon|sddm|lightdm|ksecretd|kwallet|plasma-welcome|dconf-service' | grep -v -E 'grep -E|qorch-test-report' || true
  echo "--- target package versions"
  for p in plasma-workspace plasma-desktop plasma-meta plasma-welcome sddm gnome-shell gnome-session gdm gnome-tour lightdm lightdm-gtk-greeter fcitx5 fcitx5-chinese-addons kwallet kwallet-pam noto-fonts-cjk wqy-microhei; do
    q=$(pacman -Q "$p" 2>/dev/null) && echo "$q" || echo "$p <not-installed>"
  done
  echo "--- ownership"
  stat -c '%u:%g %a %n' "$HOME" "$HOME/.local" "$HOME/.local/share" "$HOME/.config" "$HOME/.config/fcitx5" "$HOME/.local/share/kwalletd" 2>&1 || true
  echo "--- config files"
  for f in /etc/environment /etc/locale.conf /etc/gdm/custom.conf \
           /etc/dconf/profile/user /etc/dconf/db/local.d/00-qorch \
           "$HOME/.config/kwinrc" "$HOME/.config/plasma-localerc" \
           "$HOME/.config/plasma-welcomerc" "$HOME/.config/fcitx5/profile" \
           "$HOME/.config/fcitx5/conf/pinyin.conf" \
           "$HOME/.config/fcitx5/conf/notifications.conf" \
           "$HOME/.config/autostart/org.fcitx.Fcitx5.desktop" \
           "$HOME/.config/autostart/org.kde.plasma-welcome.desktop"; do
    if [ -f "$f" ]; then
      echo "### $f"
      cat "$f"
    else
      echo "### $f MISSING"
    fi
  done
  echo "### autostart directory"
  ls -la "$HOME/.config/autostart" 2>&1 || true
  echo "### wayland session files"
  ls -la /usr/share/wayland-sessions /usr/share/xsessions 2>&1 || true
  if [ "$desktop" = gnome ]; then
    echo "--- gnome desktop probes"
    echo "welcome_dialog_last_shown_version: $(gsettings get org.gnome.shell welcome-dialog-last-shown-version 2>&1 || true)"
    echo "enabled_extensions: $(gsettings get org.gnome.shell enabled-extensions 2>&1 || true)"
    if [ -e "$HOME/.local/share/gnome-shell/lock-warning-shown" ]; then
      echo "lock_warning_shown_file: present"
    else
      echo "lock_warning_shown_file: absent"
    fi
    if [ -s /etc/dconf/db/local ]; then
      echo "dconf_local_db: $(stat -c '%s bytes' /etc/dconf/db/local 2>&1 || true)"
    else
      echo "dconf_local_db: MISSING"
    fi
    echo "dconf_local_key_hits: $(grep -ao 'welcome-dialog-last-shown-version' /etc/dconf/db/local 2>/dev/null | wc -l)"
  fi
  echo "--- fcitx5 probes"
  command -v fcitx5 2>&1 || true
  fcitx5 --version 2>&1 || true
  remote_out=$(timeout 5 fcitx5-remote -n 2>&1)
  remote_rc=$?
  echo "remote_initial: $remote_out rc=$remote_rc"
  timeout 5 fcitx5-remote -s pinyin >/dev/null 2>&1; echo "switch_pinyin_rc=$?"
  timeout 5 fcitx5-remote -o >/dev/null 2>&1; echo "activate_rc=$?"
  sleep 1
  echo "remote_active: $(timeout 5 fcitx5-remote -n 2>&1 || true)"
  timeout 5 fcitx5-remote >/dev/null 2>&1; echo "remote_state_rc=$?"
  if command -v fcitx5-diagnose >/dev/null 2>&1; then
    timeout 25 fcitx5-diagnose >"$HOME/qorch-fcitx5-diagnose.txt" 2>&1 || true
    echo "### fcitx5-diagnose summary"
    grep -iE 'fcitx5.*(version|running|not)|frontend|wayland|ibus|XMODIFIERS|QT_IM|GTK_IM|error|warning|not found|not set|found|is set|enabled' \
      "$HOME/qorch-fcitx5-diagnose.txt" | head -100 || true
  else
    echo "fcitx5-diagnose not installed"
  fi
  if [ "$desktop" = kde ]; then
    echo "--- ksecretd probe"
    timeout 5 dbus-send --session --print-reply --dest=org.kde.secretservicecompat \
      / org.freedesktop.DBus.Peer.Ping >/tmp/qorch-ksecretd-activate.txt 2>&1 || true
    sleep 2
    if ! pgrep -u "$uid" -x ksecretd >/dev/null 2>&1; then
      (timeout 4 ksecretd >/tmp/qorch-ksecretd-direct.txt 2>&1 || true) &
      sleep 2
    fi
    echo "ksecretd processes:"
    pgrep -a -u "$uid" -x ksecretd 2>&1 || true
    echo "ksecretd activate output:"
    cat /tmp/qorch-ksecretd-activate.txt 2>/dev/null || true
    echo "ksecretd direct output:"
    cat /tmp/qorch-ksecretd-direct.txt 2>/dev/null || true
    sleep 2
  fi
  echo "--- notify monitor"
  nc=$(grep -ac 'member=Notify' "$notif_log" 2>/dev/null || true)
  nd=$(grep -acE 'Wayland 诊断|Wayland Diagnose|wayland-diagnose-gnome' "$notif_log" 2>/dev/null || true)
  ncp=$(grep -acE '启用云拼音|Enable Cloudpinyin|fcitx-pinyin' "$notif_log" 2>/dev/null || true)
  echo "notify_method_calls: ${nc:-0}"
  echo "notify_wayland_diag_lines: ${nd:-0}"
  echo "notify_cloudpinyin_lines: ${ncp:-0}"
  grep -aE 'member=Notify|string "Wayland|string "Wayland 诊断"|dont-show' "$notif_log" 2>/dev/null | head -40 || true
  echo "--- system journal (warnings/errors, tail)"
  sudo -n journalctl -b -p warning --no-pager -o short-iso 2>&1 | tail -80 || true
  echo "--- system journal (desktop related)"
  sudo -n journalctl -b --no-pager -o short-iso 2>&1 | \
    grep -iE 'ksecretd|kwallet|pam_kwallet|Couldn.t create directory|permission denied|fcitx|wayland.*diagnos|Wayland self diagnose|sddm-autologin|lightdm.*autologin|gdm-autologin|plasma-welcome|Welcome Center|gnome-tour|org\.gnome\.Tour|Screen Lock|lock-warning|dconf|welcome-dialog|not owned by root|executable flag not set' | \
    tail -140 || true
  echo "--- systemd units"
  sudo -n journalctl -b -u sddm --no-pager 2>&1 | tail -50 || true
  sudo -n journalctl -b -u lightdm --no-pager 2>&1 | tail -50 || true
  sudo -n journalctl -b -u gdm --no-pager 2>&1 | tail -80 || true
  echo "--- user journal"
  journalctl --user -b --no-pager -o short-iso 2>&1 | tail -150 || true
  echo "--- coredumps"
  coredumpctl list --no-pager 2>&1 | tail -20 || true
  echo "QORCH-REPORT-END desktop=$desktop"
} > "$report" 2>&1
cp -f "$report" "$saved" 2>/dev/null || true
sudo -n sh -c 'cat /tmp/qorch-desktop-report.txt > /dev/ttyS0' 2>/dev/null || true
