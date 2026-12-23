#!/usr/bin/env bash
# qorch · 镜像内定制（在 mkarchiso 构建时以 chroot 执行）
set -euo pipefail

echo "[qorch] customize_airootfs"

# 模型与探针脚本
install -d /usr/local/lib/qorch
for f in probe.sh plan.sh validate.py gfx.py; do
  if [ -f "/usr/local/lib/qorch/$f" ]; then
    chmod 755 "/usr/local/lib/qorch/$f"
  else
    echo "[qorch] 缺少 /usr/local/lib/qorch/$f" >&2
  fi
done
install -d /usr/local/lib/qorch/schema

if [ -x /usr/local/bin/doubao ]; then
  echo "[qorch] doubao: $(/usr/local/bin/doubao --version 2>/dev/null | head -1)"
  # 命令名仍是 doubao（第三方二进制固有名），只加 qorch 别名
  ln -sfn /usr/local/bin/doubao /usr/local/bin/qorch
else
  echo "[qorch] 警告：镜像里没有 doubao 二进制，向导会在登录阶段失败" >&2
fi

# systemd-firstboot 会抢 tty1 弹「Initial Setup」交互页，把向导挡住
systemctl mask systemd-firstboot.service systemd-firstboot 2>/dev/null || true
rm -f /etc/machine-id
systemd-machine-id-setup >/dev/null 2>&1 || true
ln -sf /usr/share/zoneinfo/UTC /etc/localtime

# 服务
systemctl enable qorch-console.service 2>/dev/null || true
systemctl enable NetworkManager.service 2>/dev/null || true
systemctl enable systemd-timesyncd.service 2>/dev/null || true
systemctl set-default multi-user.target

# ---------------------------------------------------------------- 包管理器就绪
# 实测：镜像里 mirrorlist 一个 Server 都没有（pacman -Sy 报「no servers configured」），
# keyring 也未初始化（pacman-key --populate 之后才能验签）。
# archinstall 一启动就 pacman -Sy，不修这两处真装必然失败。
# 源选 aliyun：这台网络下 geo.mirror.pkgbuild.com 只有 ~14KB/s，aliyun 有 ~1.1MB/s。
if [ ! -s /etc/pacman.d/mirrorlist ] || ! grep -q '^Server' /etc/pacman.d/mirrorlist; then
  cat > /etc/pacman.d/mirrorlist <<'MIRROR'
Server = https://mirrors.aliyun.com/archlinux/$repo/os/$arch
MIRROR
fi
if [ ! -d /etc/pacman.d/gnupg ] || ! pacman-key --list-keys >/dev/null 2>&1; then
  pacman-key --init >/dev/null 2>&1 || true
  pacman-key --populate archlinux >/dev/null 2>&1 || true
fi

# 首屏提示
cat > /etc/motd <<'MOTD'

  qorch - an AI-driven Arch Linux installer
  ---------------------------------------------
  The wizard runs on tty1. If it is missing:
      qorch-wizard
  Manual steps:
      probe.sh -> plan.sh -> archinstall --config（模型直出配置）
  Terminals: Ctrl+Alt+F2 for a root shell (nmtui for Wi-Fi), F1 back to the wizard
  ---------------------------------------------

MOTD

chmod 755 /usr/local/bin/qorch-wizard 2>/dev/null || true
echo "[qorch] done"
