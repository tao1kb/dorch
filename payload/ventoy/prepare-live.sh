#!/bin/bash
# 双语契约：TTY/日志一律英文（内核控制台无 CJK 字形，中文全变 ?）。
export LANG=C.UTF-8 LC_MESSAGES=C.UTF-8 LC_ALL=
# qorch · live 侧准备（由 qorch-console.service 的 ExecStartPre 调用）
#
# 两件事：
#   1. 等网络真的通（systemd.run 阶段 DNS 还没起来，boot.sh 里装不了包）
#   2. 装 nodejs —— doubao -p 的 js-service 依赖它，官方 live 不带
# 日志写 /run/qorch/prepare.log，也在 Ventoy 盘留一份便于宿主取证。
set -u

P=/run/ventoy/QORCH
RUN=/run/qorch
mkdir -p "$RUN"
LOG=$RUN/prepare.log
exec >>"$LOG" 2>&1
echo "=== prepare $(date -Is) ==="

# D-Bus 必须显式起：官方 releng live 到 multi-user 后 dbus/logind 都没起（实测
# /run/dbus 不存在），archinstall 在 device modifications 之后会跑
# `timedatectl show -p NTSynchronized`，连不上 system bus 就 SysCallError 退出，
# 盘只写到一半（实测剩一个 512M ESP，btrfs 分区都没建）。
# 兜底。真正该负责的是 qorch-console.service 里的 Wants=dbus.service：
# After= 只排序不拉起，靠它等 dbus 是等不到的。
systemctl start dbus.service 2>/dev/null || echo "!! dbus failed to start"

# 源用测过的（官方 live 的 reflector 在无网时会留一个空 mirrorlist）
# 地址唯一出处：payload/ventoy/mirror.conf，与 boot.sh 共用，支持内核参数 qorch.mirror= 覆盖。
if ! grep -q '^Server' /etc/pacman.d/mirrorlist 2>/dev/null; then
  if [ -f "$P/mirror.conf" ]; then
    . "$P/mirror.conf"
    printf 'Server = %s/$repo/os/$arch\n' "$QORCH_PACMAN_MIRROR" > /etc/pacman.d/mirrorlist
    echo "mirror: $QORCH_PACMAN_MIRROR"
  else
    echo "!! mirror.conf missing at $P/mirror.conf; keeping live default mirrorlist"
  fi
fi

for i in $(seq 1 60); do
  if curl -fsS --max-time 5 -o /dev/null https://archlinux.org 2>/dev/null; then
    echo "network ready after ${i}x2s"
    break
  fi
  sleep 2
done
if ! curl -fsS --max-time 5 -o /dev/null https://archlinux.org 2>/dev/null; then
  echo "!! no network within 120s; stage_network will keep waiting"
fi

# 唯一必须的依赖：nodejs —— doubao -p 的 js-service 靠它，官方 live 不带。
# dialog / python-pillow / xorg+xterm / xorg-xwininfo / feh / ttf-dejavu 随 X 方案一起删了：
# 向导自己用 ask() 读数字，不需要对话框；二维码交给 CLI 自己出 png；
# 控制台只说英文，不需要字体。
# wqy-microhei + freetype2 留给 lvgl 那一层，等 lvgl 接进 live 再加。
# freetype2 + wqy-microhei 是 lvgl 层的依赖（矢量中文，不用 noto-cjk 那 299MB）。
# 只装这三个包：nodejs 给 doubao 的 js-service，另两个给 qorch-ui。
if ! command -v node >/dev/null 2>&1 \
   || [ ! -f /usr/lib/libfreetype.so.6 ] \
   || [ ! -f /usr/share/fonts/wenquanyi/wqy-microhei/wqy-microhei.ttc ]; then
  pacman -Sy --noconfirm --needed nodejs freetype2 wqy-microhei \
    || echo "!! dependency install failed (node / freetype2 / wqy-microhei)"
fi
node --version 2>/dev/null | sed 's/^/node: /'
# 调试收件箱：宿主机写 inbox.sh，guest 执行、结果写 out.txt。必须在 9p 上（宿主可见）。
# 关键：起成独立 unit。console.service 主进程一退，systemd 会把同 cgroup 的残余进程
# 一起收掉（默认 KillMode=control-group），直接 setsid 挡不住——踩过一次。
AGP=/run/payload/QORCH
[ -d "$AGP" ] || AGP=$P
if [ -f "$AGP/agent.sh" ]; then
  systemctl reset-failed qorch-agent >/dev/null 2>&1 || true
  systemd-run --no-block --collect --unit=qorch-agent --setenv=P="$AGP" \
    /bin/sh "$AGP/agent.sh" >/dev/null 2>&1 \
    && echo "agent: started ($AGP)" || echo "agent: start failed"
fi

cp -f "$LOG" "$P/prepare.log" 2>/dev/null || true
echo "=== prepare done ==="
