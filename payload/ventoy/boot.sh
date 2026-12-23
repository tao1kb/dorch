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
# 不打 ISO、不改官方 rootfs。整机只用两个 VT：tty1 向导/doubao CLI，tty2 root shell。
set -u

# 脚本优先走 9p 共享（宿主目录直接映射进 guest）：迭代期改完就生效，不用重灌镜像。
# 共享没挂上时回落到 Ventoy 盘上的那份。
mkdir -p /run/payload 2>/dev/null || true
if mount -t 9p -o trans=virtio,version=9p2000.L payload9p /run/payload 2>/dev/null \
   && [ -d /run/payload/QORCH ]; then
  P=/run/payload/QORCH
  echo "payload: 9p share (host)"
  # agent 的启动点不在这里：prepare-live.sh 负责（它能用独立 systemd unit 起，
  # 不会被 console.service 的 cgroup 收掉）。boot.sh 只管挂 9p。

  # 自检入口：共享目录里放 debug.sh，启动就跑，结果写回 debug.out。
  # 迭代期靠这个看现场，不再靠截图、也不用重灌镜像。
  if [ -f "$P/debug.sh" ]; then
    echo "debug.sh: running -> $P/debug.out"
    sh "$P/debug.sh" > "$P/debug.out" 2>&1 &
  fi
else
  P=${P:-/run/ventoy/QORCH}
  echo "payload: ventoy disk"
fi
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

# 2. 安装器本体 + doubao 的运行壳
#    CLI 不再内置（内置一棵 app 树 338M，又大又不能保持最新）。
#    现场从 npm 拉，钉版本；live 里装在 /usr/local，登录态落在 tmpfs。
install -d /usr/local/lib/qorch /usr/local/bin
cp -a "$P"/provider/. /usr/local/lib/qorch/
chmod 755 /usr/local/lib/qorch/probe.sh /usr/local/lib/qorch/plan.sh \
          /usr/local/lib/qorch/validate.py

# 运行根：CLI 的 app/配置/缓存全在这里，退出即散，不进镜像也不进装好的系统
install -d /run/doubao/.local/share /run/doubao/.config /run/doubao/.cache

cat > /usr/local/bin/doubao <<'WRAP'
#!/bin/sh
# doubao CLI 的运行壳：只管环境，二进制在 npm 全局安装位。
export HOME=/run/doubao
export XDG_DATA_HOME=/run/doubao/.local/share
export XDG_CONFIG_HOME=/run/doubao/.config
export XDG_CACHE_HOME=/run/doubao/.cache
CLI=/run/doubao/lib/node_modules/@bytedance/doubao-cli/scripts/run.cjs
if [ ! -f "$CLI" ]; then
  echo "doubao CLI not installed yet: run qorch-login (or npm i -g @bytedance/doubao-cli)" >&2
  exit 127
fi
exec node "$CLI" "$@"
WRAP
chmod 755 /usr/local/bin/doubao
# CLI 命令名保持 doubao：那是第三方二进制的固有名，改名会打断它自己的自举。
# 只加一条别名，用户敲 qorch 也通（实测 run.cjs 与 ELF 两种入口在别名下 --version 正常）。
ln -sfn /usr/local/bin/doubao /usr/local/bin/qorch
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

# 3. node / dialog 不在这里装：这个阶段 DNS 还没起来（实测 Could not resolve host），
#    装包交给 qorch-console.service 的 ExecStartPre=prepare-live.sh，它在网络就绪后再动手。

echo "--- version self-check ---"
command -v doubao >/dev/null && echo "doubao shell: /usr/local/bin/doubao"
[ -f /run/doubao/lib/node_modules/@bytedance/doubao-cli/scripts/run.cjs ] \
  && echo "doubao CLI: installed" || echo "doubao CLI: not installed yet (pulled at sign-in)"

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
systemd-run --unit=doubao-logsync --collect --property=Type=simple \
  /bin/sh -c 'while :; do cp -f /run/qorch/*.log /run/ventoy/QORCH/ 2>/dev/null; sleep 5; done' \
  >/dev/null 2>&1 || echo "!! log sync failed to start"

# 6. 起向导：交给 systemd 托管。
#    踩过的坑：用 `openvt ... &` 在 systemd.run 的 oneshot 里起后台进程，unit 一退出
#    cgroup 被回收，向导跟着被杀（ps 里什么都看不到）。所以装成 service 再 start。
install -m 755 "$P"/prepare-live.sh /usr/local/lib/qorch/prepare-live.sh
install -m 644 "$P"/qorch-console.service /etc/systemd/system/qorch-console.service
systemctl daemon-reload

# 官方 live 默认在 tty1 autologin 一个 root shell，会跟 dialog 抢键盘
systemctl stop getty@tty1.service 2>/dev/null || true
systemctl mask getty@tty1.service 2>/dev/null || true

# --no-block：ExecStartPre 要等网络+装包（可能一两分钟），别把 boot.sh 堵在这里
systemctl start --no-block qorch-console.service
sleep 2

echo "--- diagnostics ---"
systemctl is-active qorch-console.service
ps -eo pid,args | grep -E "qorch-wizard|prepare-live" | grep -v grep
echo "=== boot.sh done; qorch-console.service starts the wizard on tty1 ==="
