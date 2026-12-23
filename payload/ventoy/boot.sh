#!/bin/bash
# 双语契约：TTY/日志一律英文（内核控制台无 CJK 字形，中文全变 ?）。
export LANG=C.UTF-8 LC_MESSAGES=C.UTF-8 LC_ALL=
# qorch · Ventoy 外挂引导脚本
#
# 由内核参数 systemd.run=/run/ventoy/QORCH/boot.sh 在官方 Arch live 上执行（root）。
# 前置条件：systemd.mount-extra=LABEL=Ventoy:/run/ventoy:vfat 已把盘挂到 /run/ventoy
#    （不能挂 /mnt：archinstall 的安装根就在 /mnt，会互相覆盖）。
#
# 它只做四件事：让 live 能装包 → 把 CLI 运行时和安装器放到位 → 起向导 → 留日志。
# 不打 ISO、不改官方 rootfs。整机只用两个 VT：tty1 向导/CLI，tty2 root shell。
set -u

# payload 只从 Ventoy 数据分区读。旧版尝试挂 9p 宿主共享（payload9p）作迭代调试，
# 真机和 QEMU 里都没有这个通道，只会在内核日志里刷
# "9pnet_virtio: no channels available for device payload9p"。已删除。
P=/run/ventoy/QORCH
echo "payload: ventoy disk"
RUN=/run/qorch
mkdir -p "$RUN"
# 日志直接落 Ventoy 盘：live 里卡住时宿主 mtype 就能读，不用猜
LOG="$P/boot.log"
: > "$LOG" 2>/dev/null || LOG="$RUN/boot.log"
exec >>"$LOG" 2>&1
echo "=== qorch ventoy boot $(date -Is) ==="

# 0. payload 必须在
if [ ! -d "$P" ]; then
  echo "!! payload not found at $P - is the Ventoy data partition mounted?" >&2
  exit 1
fi

# 1. 包管理器先能用：官方 live 的 mirrorlist 由 reflector 现生成，网络慢时 archinstall
#    一启动的 pacman -Sy 会假死；直接钉一个测过的源，keyring 缺了就补。
#    源地址的唯一出处是 payload/ventoy/mirror.conf（可用内核参数 qorch.mirror= 覆盖），
#    这里不再硬写域名——以前两处各写一份，改一处就漂移。
if [ -f "$P/mirror.conf" ]; then
  . "$P/mirror.conf"
  printf 'Server = %s/$repo/os/$arch\n' "$QORCH_PACMAN_MIRROR" > /etc/pacman.d/mirrorlist
  echo "mirror: $QORCH_PACMAN_MIRROR"
else
  echo "!! mirror.conf missing at $P/mirror.conf; keeping live default mirrorlist"
fi
if ! pacman-key --list-keys >/dev/null 2>&1; then
  pacman-key --init
  pacman-key --populate archlinux
fi

# 2. 安装器本体 + qoder 引擎工具
#    引擎不内置（qoderclicn 约 205M，塞进 U 盘既大又不保鲜）。
#    只放拉取脚本，登录前由 login.sh 现场拉 qoderclicn；登录态落在 tmpfs。
install -d /usr/local/lib/qorch /usr/local/bin
cp -a "$P"/provider/. /usr/local/lib/qorch/
chmod 755 /usr/local/lib/qorch/probe.sh /usr/local/lib/qorch/plan.sh \
          /usr/local/lib/qorch/validate.py
install -m 755 "$P"/pull-engines.sh /usr/local/bin/qorch-engines

# 引擎运行根：凭据/配置/缓存全在 /run（tmpfs），退出即散，不进镜像也不进装好的系统
install -d /run/qorch/engines /run/qoder-cn /run/qoder-runtime
chmod 700 /run/qoder-cn /run/qoder-runtime 2>/dev/null || true
# qoderclicn 1.2.4 未设置 ui.language 时强制英文（不看 LANG）；默认简体中文。
printf '{"ui":{"language":"zh-CN"}}\n' > /run/qoder-cn/settings.json
chmod 600 /run/qoder-cn/settings.json 2>/dev/null || true
install -m 755 "$P"/qorch-wizard /usr/local/bin/qorch-wizard
install -m 755 "$P"/status.sh /usr/local/bin/qorch-status
install -m 755 "$P"/login.sh /usr/local/bin/qorch-login
install -m 644 "$P"/ui.sh /usr/local/lib/qorch/ui.sh
# lvgl 显示层：登录二维码用它在 tty9 全屏画，不经过 X。
install -m 755 "$P"/qorch-ui /usr/local/bin/qorch-ui
# 界面必须有人看门：它崩过一次（rc=139），没人拉起时 framebuffer 就停在最后一帧，
# 用户看到的是"死机"，安装其实还在跑。交给 systemd，别用 setsid 的临时进程。
install -m 755 "$P"/qorch-ui-watch /usr/local/bin/qorch-ui-watch
install -m 644 "$P"/qorch-ui-live.service /etc/systemd/system/qorch-ui-live.service
install -d /etc/systemd/system/multi-user.target.wants
ln -sfn /etc/systemd/system/qorch-ui-live.service \
  /etc/systemd/system/multi-user.target.wants/qorch-ui-live.service

# 这里只装三个小 shell 组件。framebuffer 终端(tty/)、X+xterm(graphic.sh)、
# PIL 二维码卡片(qrcard/qrfilter/qrlogin) 已删除 —— 中文由 lvgl 那一层负责，
# 控制台只管英文。少装一份，就少一处"改了没生效"。

# 3. qrencode / freetype2 不在这里装：这个阶段 DNS 还没起来（实测 Could not resolve host），
#    装包交给 qorch-console.service 的 ExecStartPre=prepare-live.sh，它在网络就绪后再动手。

echo "--- version self-check ---"
command -v qoderclicn >/dev/null && echo "qoderclicn shell: /usr/local/bin/qoderclicn"
[ -x /run/qorch/engines/qoder/qoderclicn ] \
  && echo "qoderclicn: installed" || echo "qoderclicn: not installed yet (pulled at sign-in)"

# 4. 第二个 VT：tty2 root shell。
#    官方 live 只在 tty1 autologin，没有 tty2。向导在 tty1 全屏，出问题时需要一个
#    能敲命令的地方看现场（cat /run/qorch/wizard.log 之类），不用重启虚拟机。
if [ -f /etc/systemd/system/getty@tty1.service.d/autologin.conf ]; then
  mkdir -p /etc/systemd/system/getty@tty2.service.d
  sed 's/tty1/tty2/' /etc/systemd/system/getty@tty1.service.d/autologin.conf \
    > /etc/systemd/system/getty@tty2.service.d/autologin.conf
  systemctl daemon-reload
  systemctl start getty@tty2.service 2>/dev/null || echo "!! tty2 shell failed to start"
  # 串口也给一个 root shell：QEMU/真机都能用 -serial 接进来看现场，不用截图猜。
  mkdir -p /etc/systemd/system/serial-getty@ttyS0.service.d
  sed 's/tty1/ttyS0/' /etc/systemd/system/getty@tty1.service.d/autologin.conf \
    > /etc/systemd/system/serial-getty@ttyS0.service.d/autologin.conf
  systemctl daemon-reload
  systemctl start serial-getty@ttyS0.service 2>/dev/null || echo "!! serial getty failed"
else
  echo "!! tty1 autologin not configured; start tty2 by hand"
fi

# 5. 日志同步：每 5 秒把 /run/qorch/*.log 抄到 Ventoy 盘。
#    向导进程还活着时服务不会 stop，ExecStopPost 不会跑 —— 不这么做就得等它退出
#    才能取证，卡住的时候等于没有日志。
systemd-run --unit=qorch-logsync --collect --property=Type=simple \
  /bin/sh -c 'while :; do cp -f /run/qorch/*.log /run/ventoy/QORCH/ 2>/dev/null; sync /run/ventoy/QORCH 2>/dev/null; sleep 5; done' \
  >/dev/null 2>&1 || echo "!! log sync failed to start"

# 6. 起向导：交给 systemd 托管。
#    踩过的坑：用 `openvt ... &` 在 systemd.run 的 oneshot 里起后台进程，unit 一退出
#    cgroup 被回收，向导跟着被杀（ps 里什么都看不到）。所以装成 service 再 start。
# LVGL 的中文字体从盘上带，不往 live 装字体包：字符环境保持纯英文，中文只出现在 LVGL 层。
# 字体不是仓库内容（19MB，不进 git），造盘脚本从 qorch-work/fonts 注入。
if [ -f "$P"/fonts/wqy-microhei.ttc ]; then
  install -D -m 644 "$P"/fonts/wqy-microhei.ttc /usr/local/share/fonts/qorch/wqy-microhei.ttc
else
  echo "!! font missing on payload: $P/fonts/wqy-microhei.ttc (LVGL 中文会空白)"
fi
install -m 755 "$P"/prepare-live.sh /usr/local/lib/qorch/prepare-live.sh
install -m 644 "$P"/qorch-console.service /etc/systemd/system/qorch-console.service
systemctl daemon-reload

# 官方 live 默认在 tty1 autologin 一个 root shell，会跟 dialog 抢键盘
systemctl stop getty@tty1.service 2>/dev/null || true
systemctl mask getty@tty1.service 2>/dev/null || true

# 不解绑 fbcon（vtcon1）：解绑会让所有 VT 一起死，tty2 救援通道和黑屏恢复全没，
# 这是 docs/live-pitfalls.md 明令禁止的坑。lvgl 靠 chvt 到空 VT + 独占 /dev/fb0 工作。

# --no-block：ExecStartPre 要等网络+装包（可能一两分钟），别把 boot.sh 堵在这里
systemctl start --no-block qorch-console.service
sleep 2

echo "--- diagnostics ---"
systemctl is-active qorch-console.service
ps -eo pid,args | grep -E "qorch-wizard|prepare-live" | grep -v grep
echo "=== boot.sh done; qorch-console.service starts the wizard on tty1 ==="
