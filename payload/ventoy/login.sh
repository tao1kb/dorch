#!/bin/bash
# 双语契约：TTY/日志一律英文（内核控制台无 CJK 字形，中文全变 ?）。
export LANG=C.UTF-8 LC_MESSAGES=C.UTF-8 LC_ALL=
# qorch 登录：qoderclicn 走浏览器/设备授权，URL 由 qrencode 画成 PNG，
# lvgl 全屏显示，手机扫那一屏。
#
# 几条实测约束：
#   1. qoderclicn 是原生二进制（约 205 MiB），现场从 static.qoder.com.cn 拉，校验 sha256。
#   2. 终端字符画二维码扫不出来；lvgl 直接写 /dev/fb0，必须独占没人写的 VT（tty9）。
#   3. 登录 URL 里带 machine_token/challenge，不能落日志、不能进屏幕文字、不能拷到 U 盘。
#   4. 登录态看 /run/qoder-cn/.auth/user（qArch 同款判据），不靠退出码。
#
# 退出码：0 = 已登录，1 = 未登录/超时，5 = 引擎拉不下来。
set -u
QENG=${QENG:-/run/qorch/engines/qoder}
QODER_HOME=${QODER_HOME:-/root}
QODER_CFG=${QODER_CFG:-/run/qoder-cn}
QODER_RUNTIME=${QODER_RUNTIME:-/run/qoder-runtime}
QODER_VER=${QODER_VER:-1.2.4}
CLI="$QENG/qoderclicn"
export HOME="$QODER_HOME" NO_BROWSER=true XDG_RUNTIME_DIR="$QODER_RUNTIME"
mkdir -p "$QODER_CFG" "$QODER_RUNTIME" "$QENG" 2>/dev/null || true
# 凭据在 QODER_CFG/.auth 下；目录统一收紧到 0700。
chmod 700 "$QODER_CFG" "$QODER_RUNTIME" 2>/dev/null || true
RUN=${QORCH_RUN_DIR:-/run/qorch}
SYNC=${QORCH_SYNC_DIR:-/run/ventoy/QORCH}
mkdir -p "$RUN"
LOG=$RUN/qr.log

QR=${QORCH_QR:-/tmp/qr.png}
LOGIN_OUT=""
LOGIN_IN=""
LOGIN_PID=""

cleanup() {
  stop_pump 2>/dev/null || true
  [ -n "${LOGIN_PID:-}" ] && kill "$LOGIN_PID" 2>/dev/null || true
  rm -f "$QR" 2>/dev/null || true
  [ -n "${LOGIN_OUT:-}" ] && rm -f "$LOGIN_OUT" 2>/dev/null || true
  [ -n "${LOGIN_IN:-}" ] && rm -f "$LOGIN_IN" 2>/dev/null || true
  cp -f "$LOG" "$SYNC/qr.log" 2>/dev/null || true
}
trap cleanup EXIT INT TERM HUP

# 上屏白名单（唯一出口）。规则只活在 ui-filter.sh 里。
if [ -f "$SYNC/ui-filter.sh" ]; then
  . "$SYNC/ui-filter.sh"
elif [ -f "$(dirname "$0")/ui-filter.sh" ]; then
  . "$(dirname "$0")/ui-filter.sh"
else
  qorch_ui_filter() { grep -aE '^\[[0-9][0-9]:[0-9][0-9]:[0-9][0-9]\] |^!! '; }
fi

cli_status() { printf '%s\n%s\n' "$1" "$2" > "$RUN/cli-status.txt" 2>/dev/null || true; }
info() { printf '[%s] %s\n' "$(date +%T)" "$*" >> "$LOG"; }

qcall() {
  env HOME="$QODER_HOME" NO_BROWSER=true XDG_RUNTIME_DIR="$QODER_RUNTIME" \
    "$CLI" --config-dir "$QODER_CFG" "$@"
}

ui_note() {
  printf '%s' "$1" > "$RUN/ui-title"
  printf '%s' "$2" > "$RUN/ui-sub"
  printf '%s' "${3:-0}" > "$RUN/ui-pct"
  printf '%s' "" > "$RUN/ui-line"
  printf '%s' "$(printf '%02d / %02d' 4 13)" > "$RUN/ui-step"
  printf 'prog' > "$RUN/ui-page"
}

stream_lines() {
  local tmp="$RUN/.ui-stream.$$" out
  out=$(tail -c 20000 "$LOG" 2>/dev/null | tr '\r' '\n' | qorch_ui_filter | tail -n 14)
  [ -n "$out" ] || return 0
  [ "$out" = "$(cat "$RUN/ui-stream" 2>/dev/null)" ] && return 0
  printf '%s\n' "$out" > "$tmp" 2>/dev/null && mv -f "$tmp" "$RUN/ui-stream" 2>/dev/null || rm -f "$tmp"
  return 0
}

start_pump() {
  [ -f "$RUN/.pump" ] && return 0
  : > "$RUN/.pump"
  ( while [ -f "$RUN/.pump" ]; do stream_lines; sleep 0.5; done ) &
  echo $! > "$RUN/.pump.pid"
}
stop_pump() {
  rm -f "$RUN/.pump"
  [ -f "$RUN/.pump.pid" ] && { kill "$(cat "$RUN/.pump.pid" 2>/dev/null)" 2>/dev/null || true; rm -f "$RUN/.pump.pid"; }
  return 0
}

# ---------- 引擎：现场拉 qoderclicn（约 91.6 MB 下载 / 205 MiB 落盘） ----------
ensure_engines() {
  if [ -x "$CLI" ] && qcall --version 2>/dev/null | grep -q "${QODER_VER:-1.2.4}"; then
    cli_status 100 "CLI 已在本机"; return 0
  fi
  start_pump
  if [ -x /usr/local/bin/qorch-engines ]; then
    timeout 900 /usr/local/bin/qorch-engines >> "$LOG" 2>&1 || true
  elif [ -f /usr/local/bin/pull-engines.sh ]; then
    timeout 900 bash /usr/local/bin/pull-engines.sh >> "$LOG" 2>&1 || true
  elif [ -f /run/ventoy/QORCH/pull-engines.sh ]; then
    timeout 900 bash /run/ventoy/QORCH/pull-engines.sh >> "$LOG" 2>&1 || true
  fi
  stop_pump
  if [ -x "$CLI" ] && qcall --version >/dev/null 2>&1; then
    cli_status 100 "CLI 就绪"; return 0
  fi
  info "qoderclicn install failed; tail:"
  tail -5 "$LOG" >> "$LOG" 2>/dev/null || true
  return 5
}

# ---------- 登录态：只认 QODER_CFG/.auth/user ----------
logged_in() {
  [ -s "$QODER_CFG/.auth/user" ]
}

# 凭据文件在登录事务中间就会出现；再用 status 确认会话真的可用。
# 输出里可能有账号信息，只在本机变量里解析，不写日志。
session_ok() {
  logged_in || return 1
  local st
  st=$(timeout 20 "$CLI" --config-dir "$QODER_CFG" status --output json 2>/dev/null) || return 1
  printf '%s' "$st" | tr -d '[:space:]' | grep -q '"logged_in":true'
}

# ---------- 出码：启动 login 拿 URL → qrencode 画 PNG ----------
# stdout/stderr 写到 /run/qorch 下 0600 临时文件（tmpfs，不带 .log 后缀，
# 不会被日志同步拷到 Ventoy 盘）。URL 里有 machine_token，绝不写进 $LOG。
issue_code() {
  local out=$1 in=$2 i url
  : > "$out" || return 1
  chmod 600 "$out" 2>/dev/null || true
  printf 'y\n' > "$in" || return 1
  chmod 600 "$in" 2>/dev/null || true
  # 直接起 timeout（不套管道子 shell）：$LOGIN_PID 就是真正的 login 进程，
  # 等待/终止都不会留下孤儿 qoderclicn 握着凭据锁。
  timeout 320 "$CLI" --config-dir "$QODER_CFG" login < "$in" > "$out" 2>&1 &
  LOGIN_PID=$!

  url=""
  for i in $(seq 1 90); do
    url=$(grep -aoE 'https?://[^[:space:]"<>]+' "$out" 2>/dev/null \
          | grep -i '/device' | head -1 | tr -d '\r')
    [ -n "$url" ] && break
    kill -0 "$LOGIN_PID" 2>/dev/null || break
    sleep 1
  done
  if [ -z "$url" ]; then
    kill "$LOGIN_PID" 2>/dev/null || true
    wait "$LOGIN_PID" 2>/dev/null || true
    LOGIN_PID=""
    info "login gave no device URL"
    return 1
  fi

  rm -f "$QR" "$RUN/qr.new"
  if ! qrencode -t PNG32 -o "$RUN/qr.new" -s 8 -m 4 -l M "$url" >> "$LOG" 2>&1; then
    info "qrencode failed"
    kill "$LOGIN_PID" 2>/dev/null || true
    wait "$LOGIN_PID" 2>/dev/null || true
    LOGIN_PID=""
    rm -f "$RUN/qr.new"
    return 1
  fi
  [ -s "$RUN/qr.new" ] || return 1
  chmod 600 "$RUN/qr.new" 2>/dev/null || true
  mv -f "$RUN/qr.new" "$QR"
  printf 'qr\n' > "$RUN/ui-login" 2>/dev/null || true
  info "qr issued $(stat -c%s "$QR" 2>/dev/null) bytes"
  return 0
}

# ---------- 主流程 ----------
rm -f "$QR" "$RUN/ui-login" "$RUN/qr.new"
cli_status 0 "准备中"
printf '准备您的 CLI' > "$RUN/ui-title"
printf '现场下载 qoderclicn 1.2.4（约 92 MB）并校验 sha256；不预置在安装盘里。' > "$RUN/ui-sub"
printf '04 / 13' > "$RUN/ui-step"
printf 'install' > "$RUN/ui-page"
: > "$RUN/ui-stream" 2>/dev/null || true

if ! pgrep -x qorch-ui >/dev/null 2>&1; then
  chvt 9 2>/dev/null || true
  sleep 0.5
  setsid /usr/local/bin/qorch-ui >>"$LOG" 2>&1 </dev/null &
fi
sleep 0.5

if ! ensure_engines; then
  printf 'fail\n' > "$RUN/ui-login" 2>/dev/null || true
  ui_note "拉不到 CLI" "这条通道要先装好 qoderclicn 才能出二维码。检查网络后重试；不想扫码就走「手动 archinstall」。" 0
  exit 5
fi

# 已经登录过（live 里扫过一次、重跑向导）：别再去拉码 —— 屏幕会停在"等待生成二维码"。
if logged_in; then
  if session_ok; then
    printf 'ok\n' > "$RUN/ui-login" 2>/dev/null || true
    printf 'login' > "$RUN/ui-page"
    info "already signed in; no QR"
    printf '\n  Already signed in.\n\n'
    sleep 2
    exit 0
  fi
  info "saved credentials present but status is not logged in; requesting a new QR"
fi
printf 'login' > "$RUN/ui-page"
sleep 1

# 同一时刻只允许一个登录实例：两路同时 login 会互相清 qr.png。
exec 9>"$RUN/login.lock"
if ! flock -n 9; then
  info "another login.sh holds the lock; exit"
  exit 1
fi

pkill -f 'qoderclicn.* login' 2>/dev/null || true
sleep 1

# 一轮：启动 login → 拿 URL 出码 → 等扫码并让 login 自己收尾；最多三轮。
round=0
while [ "$round" -lt 3 ]; do
  round=$((round + 1))
  LOGIN_OUT="$RUN/.qoder-login.$$.$round"
  LOGIN_IN="$RUN/.qoder-login-in.$$.$round"
  if ! issue_code "$LOGIN_OUT" "$LOGIN_IN"; then
    rm -f "$LOGIN_OUT" "$LOGIN_IN" "$QR"
    LOGIN_OUT=""; LOGIN_IN=""
    info "issue_code failed (round $round)"
    printf 'fail\n' > "$RUN/ui-login" 2>/dev/null || true
    ui_note "生成二维码失败" "qoderclicn login 没给出授权链接。检查网络后重试。" 0
    exit 1
  fi

  i=0
  auth_seen=0
  auth_at=0
  while [ "$i" -lt 150 ]; do   # 150×2s ≈ 5 分钟
    kill -0 "$LOGIN_PID" 2>/dev/null || break
    if logged_in; then
      if [ "$auth_seen" -eq 0 ]; then
        auth_seen=1
        auth_at=$i
        info "sign-in saved; waiting for qoderclicn login to finish"
      elif [ $((i - auth_at)) -ge 60 ]; then
        info "qoderclicn login still running 60s after sign-in; stopping it"
        kill "$LOGIN_PID" 2>/dev/null || true
        break
      fi
    fi
    sleep 2
    i=$((i + 2))
  done

  if kill -0 "$LOGIN_PID" 2>/dev/null; then
    kill "$LOGIN_PID" 2>/dev/null || true
  fi
  wait "$LOGIN_PID" 2>/dev/null || true
  LOGIN_PID=""
  rm -f "$LOGIN_OUT" "$LOGIN_IN"
  LOGIN_OUT=""; LOGIN_IN=""

  if session_ok; then
    # 先写"已登录"再删图：顺序反了界面会先退回"等待生成二维码"，用户以为没扫上。
    printf 'ok\n' > "$RUN/ui-login" 2>/dev/null || true
    printf 'login' > "$RUN/ui-page"
    rm -f "$QR"
    printf '\n  Signed in. Continuing...\n\n'
    sleep 3
    exit 0
  fi
  rm -f "$QR"
  if logged_in; then
    info "credentials saved but qoderclicn status is not logged in"
  fi
  info "round $round code expired or login failed"
  printf 'pending\n' > "$RUN/ui-login" 2>/dev/null || true
  sleep 1
done

printf 'fail\n' > "$RUN/ui-login" 2>/dev/null || true
rm -f "$QR"
info "not signed in after 3 rounds"
printf '\n  Not signed in yet.\n\n'
exit 1
