#!/bin/bash
# 双语契约：TTY/日志一律英文（内核控制台无 CJK 字形，中文全变 ?）。
export LANG=C.UTF-8 LC_MESSAGES=C.UTF-8 LC_ALL=
# qorch 登录：qianwen CLI 走 device flow，URL 由 qrgen.js 画成 PNG，lvgl 全屏显示，手机扫那一屏。
#
# 为什么不是 CLI 自己出码：qianwen 只给 verification_url（JSON），不出 PNG。
# 我们用它自带的 qrcode-generator 出矩阵，再用 node zlib 手写灰度 PNG（qrgen.js）。
#
# 三条都踩过：
#   1. 终端字符画二维码扫不出来 —— 字符格有字距行距，扫码器看到"被描边的棋盘"。
#   2. feh + X 要装 xorg-server，为一张图付整个 X 不值得。
#   3. lvgl 直接写 /dev/fb0，必须独占没人写的 VT：向导在 tty1，这里用 tty9。
#
# 退出码：0 = 已登录，1 = 未登录/超时，5 = 引擎拉不下来。
set -u
QENG=${QENG:-/run/qorch/engines/qianwen}
export HOME=$QENG XDG_CONFIG_HOME=$QENG/.config XDG_CACHE_HOME=$QENG/.cache
export QIANWEN_CONFIG_DIR=$QENG
mkdir -p "$XDG_CONFIG_HOME" "$XDG_CACHE_HOME" 2>/dev/null || true
# CLI 自建目录是 0755，凭据就躺在里面；这里统一收紧（实测，见 docs/QORCH-PROBE.md）
chmod 700 "$QENG" "$XDG_CONFIG_HOME" 2>/dev/null || true
RUN=/run/qorch
SYNC=/run/ventoy/QORCH
mkdir -p "$RUN"
LOG=$RUN/qr.log
trap 'cp -f "$LOG" "$SYNC/qr.log" 2>/dev/null || true' EXIT

# 上屏白名单（唯一出口）。规则只活在 ui-filter.sh 里。
if [ -f "$SYNC/ui-filter.sh" ]; then
  . "$SYNC/ui-filter.sh"
elif [ -f "$(dirname "$0")/ui-filter.sh" ]; then
  . "$(dirname "$0")/ui-filter.sh"
else
  qorch_ui_filter() { grep -aE '^\[[0-9][0-9]:[0-9][0-9]:[0-9][0-9]\] |^!! '; }
fi

QR=/tmp/qr.png
QRGEN="${QRGEN:-/usr/local/bin/qrgen.js}"
CLI="$QENG/node_modules/.bin/qianwen"

cli_status() { printf '%s\n%s\n' "$1" "$2" > "$RUN/cli-status.txt" 2>/dev/null || true; }
info() { printf '[%s] %s\n' "$(date +%T)" "$*" >> "$LOG"; }

ui_note() {
  printf '%s' "$1" > "$RUN/ui-title"
  printf '%s' "$2" > "$RUN/ui-sub"
  printf '%s' "${3:-0}" > "$RUN/ui-pct"
  printf '%s' "" > "$RUN/ui-line"
  printf '%s' "$(printf '%02d / %02d' 3 10)" > "$RUN/ui-step"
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
trap 'stop_pump' EXIT INT TERM HUP

# ---------- 引擎：现场拉 qianwen（约 7 MiB 下载 / 25 MiB 落盘） ----------
ensure_engines() {
  if [ -x "$CLI" ] && "$CLI" version >/dev/null 2>&1; then
    cli_status 100 "CLI 已在本机"; return 0
  fi
  if ! command -v node >/dev/null 2>&1 || ! command -v npm >/dev/null 2>&1; then
    info "node/npm missing"
    return 5
  fi
  start_pump
  if [ -x /usr/local/bin/qorch-engines ]; then
    timeout 600 /usr/local/bin/qorch-engines >> "$LOG" 2>&1 || true
  else
    timeout 600 bash /usr/local/bin/pull-engines.sh >> "$LOG" 2>&1 || true
  fi
  stop_pump
  if [ -x "$CLI" ] && "$CLI" version >/dev/null 2>&1; then
    cli_status 100 "CLI 就绪"; return 0
  fi
  info "qianwen CLI 安装失败；tail:"
  tail -5 "$LOG" >> "$LOG" 2>/dev/null || true
  return 5
}

# ---------- 登录态：只认 JSON 的 authenticated 字段 ----------
logged_in() {
  [ -n "${QIANWEN_API_KEY:-${DASHSCOPE_API_KEY:-}}" ] && return 0
  local o
  o=$(timeout 15 "$CLI" auth status --format json 2>&1)
  printf '[%s] auth -> %s\n' "$(date +%T)" "$(printf %s "$o" | head -1)" >> "$LOG"
  printf '%s' "$o" | python3 -c '
import json, sys
try:
    d = json.load(sys.stdin)
except Exception:
    sys.exit(1)
sys.exit(0 if d.get("authenticated") is True else 1)
' 2>/dev/null
}

# ---------- 出码：init-only 拿 URL → qrgen.js 画 PNG ----------
issue_code() {
  local url
  url=$(timeout 40 "$CLI" auth login --init-only --format json 2>>"$LOG" \
    | python3 -c '
import json, sys
try:
    ev = json.load(sys.stdin)["events"]
    print([e["verification_url"] for e in ev if e.get("event") == "device_code"][0])
except Exception:
    sys.exit(1)
')
  [ -n "${url:-}" ] || return 1
  # 二维码生成器在 qianwen 的依赖树里，显式给路径
  QRGEN_LIB="$QENG/node_modules/qrcode-generator" \
    node "$QRGEN" "$url" "$QR" 8 >>"$LOG" 2>&1 || return 1
  [ -s "$QR" ] || return 1
  printf 'qr\n' > "$RUN/ui-login" 2>/dev/null || true
  info "qr issued $(stat -c%s "$QR" 2>/dev/null) bytes"
  return 0
}

# ---------- 主流程 ----------
rm -f "$QR" "$RUN/ui-login"
cli_status 0 "准备中"
printf 'install' > "$RUN/ui-page"

if ! pgrep -x qorch-ui >/dev/null 2>&1; then
  chvt 9 2>/dev/null || true
  sleep 0.5
  setsid /usr/local/bin/qorch-ui >>"$LOG" 2>&1 </dev/null &
fi
sleep 0.5

if ! ensure_engines; then
  printf 'fail\n' > "$RUN/ui-login" 2>/dev/null || true
  ui_note "拉不到 CLI" "这条通道要先装好 qianwen CLI 才能出二维码。检查网络和镜像源后重试；不想扫码就走「手动 archinstall」。" 0
  exit 5
fi

# 已经登录过（live 里扫过一次、重跑向导）：别再去拉码 —— 屏幕会停在"等待生成二维码"。
if logged_in; then
  printf 'ok\n' > "$RUN/ui-login" 2>/dev/null || true
  printf 'login' > "$RUN/ui-page"
  info "already signed in; no QR"
  printf '\n  Already signed in.\n\n'
  sleep 2
  exit 0
fi
printf 'login' > "$RUN/ui-page"
sleep 1

# 同一时刻只允许一个登录实例：两路同时 init 会互相清 qr.png。
exec 9>"$RUN/login.lock"
if ! flock -n 9; then
  info "another login.sh holds the lock; exit"
  exit 1
fi

pkill -f 'qianwen auth login' 2>/dev/null || true
sleep 1

# 一轮：出码 → 后台 complete 轮询 → 2 秒看一次登录态；码 5 分钟过期就换新码。
# 最多三轮，不行就明确失败（不假装登上了）。
round=0
while [ "$round" -lt 3 ]; do
  round=$((round + 1))
  if ! issue_code; then
    info "issue_code failed (round $round)"
    printf 'fail\n' > "$RUN/ui-login" 2>/dev/null || true
    ui_note "生成二维码失败" "qianwen auth login 没给出授权链接。检查网络后重试。" 0
    exit 1
  fi

  timeout 320 "$CLI" auth login --complete --timeout 300 >>"$LOG" 2>&1 &
  COMPLETE_PID=$!

  i=0
  while [ "$i" -lt 160 ]; do   # 160×2s ≈ 5 分钟，与码的有效期对齐
    if logged_in; then
      kill "$COMPLETE_PID" 2>/dev/null || true
      # 先写"已登录"再删图：顺序反了界面会先退回"等待生成二维码"，用户以为没扫上。
      printf 'ok\n' > "$RUN/ui-login" 2>/dev/null || true
      rm -f "$QR"
      printf '\n  Signed in. Continuing...\n\n'
      sleep 3
      exit 0
    fi
    sleep 2
    i=$((i + 2))
  done

  kill "$COMPLETE_PID" 2>/dev/null || true
  info "round $round code expired"
  rm -f "$QR"
  printf 'pending\n' > "$RUN/ui-login" 2>/dev/null || true
  sleep 1
done

printf 'fail\n' > "$RUN/ui-login" 2>/dev/null || true
rm -f "$QR"
info "not signed in after 3 rounds"
printf '\n  Not signed in yet.\n\n'
exit 1
