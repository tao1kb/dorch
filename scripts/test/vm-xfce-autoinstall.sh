#!/usr/bin/env bash
# qorch XFCE 自动装机测试 —— guest 端脚本（在 archiso live 环境里执行）
#
# 由宿主 scripts/run-vm-xfce-test.sh 通过 archiso 的 script= 参数下发。
# 作用：把 qemu 的虚拟盘装成一台能进 XFCE 的 Arch，然后重启。
#
# 安全护栏（硬约束，别改）：
#   目标盘必须是 /dev/vda，且 /sys/block/vda/device/model 含 QEMU。
#   这是测试用虚拟盘（qemu 的 raw 文件）；任何不满足这两条的设备一律拒绝。
set -uo pipefail

LOG=/root/qorch-xfce-auto.log
exec > >(tee -a "$LOG" /dev/ttyS0) 2>&1
MARK="QORCH-AUTOTEST"
say() { printf '\n[%s] %s\n' "$(date +%H:%M:%S)" "$*"; }
done_mark() { printf '\n%s-%s\n' "$MARK" "$1" | tee /dev/ttyS0 2>/dev/null || true; }

DISK=/dev/vda
ESP_SIZE=512M

echo "$MARK start $(date -Is)"
echo "cmdline: $(cat /proc/cmdline)"

# ---------- 0. 护栏 ----------
[ -b "$DISK" ] || { echo "!! $DISK 不存在"; done_mark FAIL-NODISK; exit 1; }
# virtio-blk 没有 device/model，得看 DMI 与驱动名：既要在 qemu 里，盘要是 virtio。
IS_QEMU=0
for f in /sys/class/dmi/id/sys_vendor /sys/class/dmi/id/product_name /sys/class/dmi/id/board_vendor; do
  grep -qi qemu "$f" 2>/dev/null && IS_QEMU=1
done
[ "$IS_QEMU" = 1 ] || { echo "!! 不在 qemu 里（sys_vendor=$(cat /sys/class/dmi/id/sys_vendor 2>/dev/null)），拒绝"; done_mark FAIL-NOTVM; exit 1; }
DRV=$(grep -o 'DRIVER=[^[:space:]]*' "/sys/block/$(basename "$DISK")/device/uevent" 2>/dev/null || echo "")
case "$DRV" in
  *virtio*) : ;;
  *) echo "!! $(basename "$DISK") 不是 virtio（$DRV），拒绝操作"; done_mark FAIL-NOTVM; exit 1 ;;
esac
SIZE=$(blockdev --getsize64 "$DISK")
echo "target: $DISK ($DRV) $(numfmt --to=iec "$SIZE")"
[ "$SIZE" -ge 8589934592 ] || { echo "!! 目标盘小于 8GiB"; done_mark FAIL-SMALL; exit 1; }

# ---------- 1. 网络 ----------
say "等网络"
for i in $(seq 1 60); do
  ping -c1 -W1 10.0.2.2 >/dev/null 2>&1 && break
  sleep 2
done
ping -c1 -W1 10.0.2.2 >/dev/null 2>&1 || { echo "!! 没有网络"; done_mark FAIL-NONET; exit 1; }

# 镜像源：live 的 reflector 生成可能很慢，直接写两份国内的。
cat > /etc/pacman.d/mirrorlist <<'EOF'
Server = https://mirrors.ustc.edu.cn/archlinux/$repo/os/$arch
EOF
pacman -Sy --noconfirm >/dev/null 2>&1 || true

# ---------- 2. 分区 ----------
say "分区 $DISK"
sgdisk --zap-all "$DISK" >/dev/null
sgdisk -n1:0:+${ESP_SIZE} -t1:ef00 -c1:"EFI" \
       -n2:0:0           -t2:8300 -c2:"root" "$DISK" >/dev/null
partprobe "$DISK" 2>/dev/null || true
sleep 1
ESP=${DISK}1
ROOT=${DISK}2
mkfs.fat -F32 -n ESP "$ESP" >/dev/null
mkfs.btrfs -f -L qorch "$ROOT" >/dev/null
mount "$ROOT" /mnt
mkdir -p /mnt/boot
mount "$ESP" /mnt/boot

# ---------- 3. 装基础系统 ----------
say "pacstrap 基础包（这步最久）"
pacstrap /mnt \
  base linux linux-firmware btrfs-progs sudo nano vim \
  networkmanager pipewire pipewire-pulse wireplumber \
  mesa xorg-server xorg-apps xf86-video-vesa \
  || { echo "!! pacstrap 基础包失败"; done_mark FAIL-PACSTRAP; exit 1; }

genfstab -U /mnt >> /mnt/etc/fstab

# ---------- 4. XFCE 与中文 ----------
# 与 provider/plan.sh 的 MAP["xfce"] 对齐：xfce4 / lightdm / pipewire-pulse /
# fcitx5-im / fcitx5-chinese-addons / noto-fonts-cjk / wqy-microhei。
# 另加 lightdm-gtk-greeter（lightdm 不带图形 greeter 会黑屏）。
say "装 XFCE"
pacstrap /mnt \
  xfce4 xfce4-goodies lightdm lightdm-gtk-greeter \
  fcitx5-im fcitx5-chinese-addons fcitx5-configtool \
  noto-fonts-cjk wqy-microhei \
  || { echo "!! XFCE 包装失败"; done_mark FAIL-XFCE; exit 1; }

# ---------- 5. chroot 配置 ----------
say "chroot 配置"
cat > /mnt/root/inside.sh <<'INSIDE'
set -u
ln -sf /usr/share/zoneinfo/Asia/Shanghai /etc/localtime
hwclock --systohc 2>/dev/null || true

sed -i 's/^#zh_CN.UTF-8/zh_CN.UTF-8/; s/^#en_US.UTF-8/en_US.UTF-8/' /etc/locale.gen
locale-gen
printf 'LANG=zh_CN.UTF-8\n' > /etc/locale.conf

printf 'qorch-xfce\n' > /etc/hostname
printf '127.0.0.1 localhost\n::1 localhost\n127.0.1.1 qorch-xfce\n' > /etc/hosts

printf 'root\n' | passwd --stdin root >/dev/null 2>&1 || echo "root" | passwd root >/dev/null 2>&1

id arch >/dev/null 2>&1 || useradd -m -G wheel,video,audio,input -s /bin/bash arch
printf 'arch\n' | passwd --stdin arch >/dev/null 2>&1 || echo "arch" | passwd arch >/dev/null 2>&1
printf '%%wheel ALL=(ALL) NOPASSWD: ALL\n' > /etc/sudoers.d/10-qorch
chmod 440 /etc/sudoers.d/10-qorch

# systemd-boot
bootctl --esp-path=/boot install >/dev/null 2>&1
cat > /boot/loader/entries/arch.conf <<EOF
title   qorch XFCE
linux   /vmlinuz-linux
initrd  /initramfs-linux.img
options root=PARTUUID=$(blkid -s PARTUUID -o value /dev/vda2) rw quiet
EOF
printf 'default arch.conf\ntimeout 3\n' > /boot/loader/loader.conf

# 首次开机别被 systemd-firstboot 抢屏
systemctl mask systemd-firstboot.service >/dev/null 2>&1 || true

# 中文字体 + 输入法环境
cat > /etc/environment <<EOF
GTK_IM_MODULE=fcitx
QT_IM_MODULE=fcitx
XMODIFIERS=@im=fcitx
EOF

# lightdm：自动登录进 XFCE（测试环境要"零键盘"到桌面）
mkdir -p /etc/lightdm/lightdm.conf.d
cat > /etc/lightdm/lightdm.conf.d/50-qorch.conf <<EOF
[Seat:*]
greeter-session=lightdm-gtk-greeter
user-session=xfce
autologin-user=arch
autologin-user-timeout=0
EOF
groupadd -r autologin 2>/dev/null || true
usermod -aG autologin arch 2>/dev/null || true

systemctl enable NetworkManager lightdm >/dev/null 2>&1

mkinitcpio -P >/dev/null 2>&1 || true
INSIDE
if ! arch-chroot /mnt bash /root/inside.sh; then
  echo "!! chroot 配置失败"; done_mark FAIL-CHROOT; exit 1
fi

say "装机完成，卸载并重启"
umount -R /mnt 2>/dev/null || true
sync
done_mark OK
systemctl reboot 2>/dev/null || reboot -f
