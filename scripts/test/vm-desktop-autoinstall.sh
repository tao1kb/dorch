#!/usr/bin/env bash
# qorch KDE / GNOME desktop VM test -- guest-side installer.
#
# Handed to archiso via script= on the kernel cmdline by
# scripts/run-vm-desktop-test.sh. Installs a real target disk using the same
# package sets as provider/plan.sh's desktop MAP and archinstall's desktop
# profile defaults, then runs the real qorch-wizard configure_desktop_im()
# directly inside the target chroot.
#
# Guard: target disk must be /dev/vda on a QEMU VM and backed by virtio.
set -uo pipefail

LOG=/root/qorch-desktop-auto.log
exec > >(tee -a "$LOG" /dev/ttyS0) 2>&1
MARK="QORCH-DESKTOP-AUTOTEST"
say() { printf '\n[%s] %s\n' "$(date +%H:%M:%S)" "$*"; }
done_mark() { printf '\n%s-%s\n' "$MARK" "$1" | tee /dev/ttyS0 2>/dev/null || true; }
get_arg() { tr ' ' '\n' < /proc/cmdline | sed -n "s/^$1=//p" | tail -1; }

DESKTOP=$(get_arg qorch_desktop)
case "$DESKTOP" in
  kde|gnome) : ;;
  *) echo "!! bad qorch_desktop='$DESKTOP'"; done_mark FAIL-DESKTOP; exit 1 ;;
esac
PORT=$(get_arg qorch_http_port)
case "$PORT" in
  ''|*[!0-9]*) PORT=8089 ;;
esac
HTTP="http://10.0.2.2:$PORT"
DISK=/dev/vda
ESP_SIZE=512M

echo "$MARK start $(date -Is) desktop=$DESKTOP"
echo "cmdline: $(cat /proc/cmdline)"

# ---------- 0. guard ----------
[ -b "$DISK" ] || { echo "!! $DISK missing"; done_mark FAIL-NODISK; exit 1; }
IS_QEMU=0
for f in /sys/class/dmi/id/sys_vendor /sys/class/dmi/id/product_name /sys/class/dmi/id/board_vendor; do
  grep -qi qemu "$f" 2>/dev/null && IS_QEMU=1
done
[ "$IS_QEMU" = 1 ] || { echo "!! not a QEMU VM"; done_mark FAIL-NOTVM; exit 1; }
DRV=$(grep -o 'DRIVER=[^[:space:]]*' "/sys/block/$(basename "$DISK")/device/uevent" 2>/dev/null || echo "")
case "$DRV" in
  *virtio*) : ;;
  *) echo "!! $(basename "$DISK") is not virtio ($DRV)"; done_mark FAIL-NOTVM; exit 1 ;;
esac
SIZE=$(blockdev --getsize64 "$DISK")
echo "target: $DISK ($DRV) $(numfmt --to=iec "$SIZE") desktop=$DESKTOP"
[ "$SIZE" -ge 8589934592 ] || { echo "!! target disk smaller than 8GiB"; done_mark FAIL-SMALL; exit 1; }

# ---------- 1. network + mirror + helper files ----------
say "waiting for network"
for _ in $(seq 1 60); do
  ping -c1 -W1 10.0.2.2 >/dev/null 2>&1 && break
  sleep 2
done
ping -c1 -W1 10.0.2.2 >/dev/null 2>&1 || { echo "!! no network"; done_mark FAIL-NONET; exit 1; }

cat > /etc/pacman.d/mirrorlist <<'EOF'
Server = https://mirrors.tuna.tsinghua.edu.cn/archlinux/$repo/os/$arch
Server = https://mirrors.ustc.edu.cn/archlinux/$repo/os/$arch
Server = https://geo.mirror.pkgbuild.com/$repo/os/$arch
EOF
if grep -q '^#DisableDownloadTimeout' /etc/pacman.conf; then
  sed -i 's/^#DisableDownloadTimeout/DisableDownloadTimeout/' /etc/pacman.conf
elif ! grep -q '^DisableDownloadTimeout' /etc/pacman.conf; then
  sed -i '/^\[options\]/a DisableDownloadTimeout' /etc/pacman.conf
fi
pacman -Sy --noconfirm >/dev/null 2>&1 || true

pacstrap_retry() {
  local log=$1
  shift
  local try
  for try in 1 2 3; do
    if pacstrap /mnt "$@" >"$log" 2>&1; then
      return 0
    fi
    echo "pacstrap attempt $try failed; retrying"
    tail -20 "$log"
    sleep 5
  done
  return 1
}

for f in qorch-wizard qorch-test-report.sh qorch-test-key.pub; do
  curl -fsSL "$HTTP/auto/$f" -o "/root/$f" || {
    echo "!! cannot fetch $f from $HTTP"; done_mark FAIL-DOWNLOAD; exit 1;
  }
done
chmod 755 /root/qorch-test-report.sh
echo "helpers fetched from $HTTP"

# ---------- 2. partition target ----------
say "partitioning $DISK"
sgdisk --zap-all "$DISK" >/dev/null
sgdisk -n1:0:+${ESP_SIZE} -t1:ef00 -c1:"EFI" \
       -n2:0:0           -t2:8300 -c2:"root" "$DISK" >/dev/null
partprobe "$DISK" 2>/dev/null || true
sleep 1
mkfs.fat -F32 -n ESP "${DISK}1" >/dev/null
mkfs.btrfs -f -L qorch "${DISK}2" >/dev/null
mount "${DISK}2" /mnt
mkdir -p /mnt/boot
mount "${DISK}1" /mnt/boot

# ---------- 3. pacstrap base ----------
say "pacstrap base packages"
pacstrap_retry /root/pacstrap-base.log \
  base linux linux-firmware btrfs-progs sudo nano vim \
  networkmanager pipewire pipewire-pulse wireplumber \
  mesa xorg-server xorg-apps xf86-video-vesa \
  openssh htop wget smartmontools xdg-utils || {
    echo "!! base pacstrap failed"; tail -40 /root/pacstrap-base.log; done_mark FAIL-PACSTRAP; exit 1;
  }

# ---------- 4. desktop packages ----------
case "$DESKTOP" in
  kde)
    PKGS="plasma-meta plasma-desktop sddm pipewire-pulse fcitx5-im \
      fcitx5-chinese-addons noto-fonts-cjk wqy-microhei"
    ;;
  gnome)
    PKGS="gnome gdm pipewire-pulse fcitx5-im \
      fcitx5-chinese-addons noto-fonts-cjk wqy-microhei"
    ;;
esac
say "pacstrap $DESKTOP packages"
# shellcheck disable=SC2086
pacstrap_retry /root/pacstrap-desktop.log $PKGS || {
  echo "!! $DESKTOP pacstrap failed"; tail -40 /root/pacstrap-desktop.log; done_mark FAIL-PACSTRAP; exit 1;
}
genfstab -U /mnt >> /mnt/etc/fstab

install -m 644 /root/qorch-wizard /mnt/root/qorch-wizard
install -m 755 /root/qorch-test-report.sh /mnt/root/qorch-test-report.sh
install -m 644 /root/qorch-test-key.pub /mnt/root/qorch-test-key.pub

# ---------- 5. chroot configure ----------
say "chroot configuration"
cat > /mnt/root/inside.sh <<'INSIDE'
set -u
desktop=${DESKTOP:?}
ln -sf /usr/share/zoneinfo/Asia/Shanghai /etc/localtime
hwclock --systohc 2>/dev/null || true

sed -i -E 's/^#(en_US\.UTF-8 UTF-8)/\1/; s/^#(zh_CN\.UTF-8 UTF-8)/\1/' /etc/locale.gen
locale-gen >/dev/null 2>&1
printf 'LANG=zh_CN.UTF-8\n' > /etc/locale.conf

printf 'qorch-%s\n' "$desktop" > /etc/hostname
printf '127.0.0.1 localhost\n::1 localhost\n127.0.1.1 qorch-%s\n' "$desktop" > /etc/hosts

printf 'root\n' | passwd --stdin root >/dev/null 2>&1 || echo root | passwd root >/dev/null 2>&1
id arch >/dev/null 2>&1 || useradd -m -G wheel,video,audio,input,render,optical,storage -s /bin/bash arch
printf 'arch\n' | passwd --stdin arch >/dev/null 2>&1 || echo arch | passwd arch >/dev/null 2>&1
printf '%%wheel ALL=(ALL) NOPASSWD: ALL\n' > /etc/sudoers.d/10-qorch
chmod 440 /etc/sudoers.d/10-qorch

install -d -m 700 /home/arch/.ssh
install -m 600 /root/qorch-test-key.pub /home/arch/.ssh/authorized_keys
install -m 755 /root/qorch-test-report.sh /usr/local/bin/qorch-test-report.sh

# systemd-boot: install to ESP; keep going with --no-variables if not booted EFI
if ! bootctl --esp-path=/boot install >/tmp/bootctl.log 2>&1; then
  echo "bootctl install failed; retrying --no-variables"
  cat /tmp/bootctl.log
  bootctl --esp-path=/boot install --no-variables >/tmp/bootctl2.log 2>&1 || true
  cat /tmp/bootctl2.log
fi
if [ ! -f /boot/EFI/BOOT/BOOTX64.EFI ] && [ -f /boot/EFI/systemd/systemd-bootx64.efi ]; then
  mkdir -p /boot/EFI/BOOT
  cp /boot/EFI/systemd/systemd-bootx64.efi /boot/EFI/BOOT/BOOTX64.EFI
fi
mkdir -p /boot/loader/entries
cat > /boot/loader/entries/arch.conf <<EOF
title   qorch $desktop
linux   /vmlinuz-linux
initrd  /initramfs-linux.img
options root=PARTUUID=$(blkid -s PARTUUID -o value /dev/vda2) rw quiet
EOF
printf 'default arch.conf\ntimeout 3\n' > /boot/loader/loader.conf
ls -l /boot/EFI/BOOT /boot/EFI/systemd >/dev/null 2>&1 || true

systemctl mask systemd-firstboot.service >/dev/null 2>&1 || true
systemctl enable NetworkManager sshd >/dev/null 2>&1 || {
  echo "!! cannot enable NetworkManager/sshd"; exit 1;
}

if [ "$desktop" = kde ]; then
  systemctl enable sddm >/dev/null 2>&1 || { echo "!! cannot enable sddm"; exit 1; }
  mkdir -p /etc/sddm.conf.d
  cat > /etc/sddm.conf.d/10-qorch-test.conf <<'EOF'
[Autologin]
User=arch
Session=plasma
EOF
else
  systemctl enable gdm >/dev/null 2>&1 || { echo "!! cannot enable gdm"; exit 1; }
  mkdir -p /etc/gdm
  cat > /etc/gdm/custom.conf <<'EOF'
[daemon]
AutomaticLoginEnable=true
AutomaticLogin=arch
EOF
fi
echo "display-manager enabled: sddm=$(systemctl is-enabled sddm 2>&1 || true) plasmalogin=$(systemctl is-enabled plasmalogin 2>&1 || true) lightdm=$(systemctl is-enabled lightdm 2>&1 || true) gdm=$(systemctl is-enabled gdm 2>&1 || true)"

# Run the real qorch helper from the repo against the target root.
if ! (
  export QORCH_RUN_DIR=/run/qorch-test QORCH_WIZARD_SOURCE_ONLY=1 HOME=/root
  # shellcheck disable=SC1091
  . /root/qorch-wizard
  configure_desktop_im "" /home/arch "$desktop"
  echo "qorch desktop_im BUNDLE_OK=$BUNDLE_OK"
  [ -f "$RUN/last-error.txt" ] && cat "$RUN/last-error.txt"
  [ "$BUNDLE_OK" = 1 ]
); then
  echo "!! qorch configure_desktop_im failed"
  exit 1
fi

# Mirror stage_bundle: root-created app entries under ~/.local/share happen
# after configure_desktop_im and before the final chown. The real bundle also
# installs 755 shims in /usr/local/bin; provide inert stand-ins here so Plasma
# desktop icons resolve Exec and are marked executable like the real bundle.
for b in qodercn qodercn-web; do
  printf '#!/bin/sh\nexit 0\n' > "/usr/local/bin/$b"
  chmod 755 "/usr/local/bin/$b"
done
install -d /home/arch/.local/share/applications /home/arch/Desktop /home/arch/.config/autostart
for d in /home/arch/.local/share/applications /home/arch/Desktop; do
  printf '[Desktop Entry]\nType=Application\nName=Qoder CLI\nExec=/usr/local/bin/qodercn\n' > "$d/qodercn.desktop"
  printf '[Desktop Entry]\nType=Application\nName=Qoder Web\nExec=/usr/local/bin/qodercn-web\n' > "$d/qodercn-web.desktop"
  chmod 755 "$d/qodercn.desktop" "$d/qodercn-web.desktop"
done
cat > /home/arch/.config/autostart/qorch-test-report.desktop <<EOF
[Desktop Entry]
Type=Application
Name=qorch desktop test report
Exec=/usr/local/bin/qorch-test-report.sh $desktop
Hidden=false
X-GNOME-Autostart-enabled=true
NoDisplay=true
EOF

# Single final ownership pass, matching qorch stage_bundle.
chown -R 1000:1000 /home/arch
if [ "$(stat -c %u:%g /home/arch/.local/share)" != "1000:1000" ]; then
  echo "!! final home ownership is wrong"
  exit 1
fi
stat -c '%u:%g %a %n' /home/arch /home/arch/.local /home/arch/.local/share /home/arch/.config

mkinitcpio -P >/dev/null 2>&1 || true
INSIDE

if ! arch-chroot /mnt /usr/bin/env DESKTOP="$DESKTOP" bash /root/inside.sh; then
  echo "!! chroot configuration failed"; done_mark FAIL-CHROOT; exit 1
fi

say "install complete; unmount and poweroff"
umount -R /mnt 2>/dev/null || true
sync
done_mark OK
sleep 1
poweroff -f
