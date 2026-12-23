#!/bin/bash
# 双语契约：TTY/日志一律英文（内核控制台无 CJK 字形，中文全变 ?）。
export LANG=C.UTF-8 LC_MESSAGES=C.UTF-8 LC_ALL=
# dorch 登录：CLI 自己出 PNG，lvgl 全屏显示，手机扫那一屏。
#
# 三条都踩过：
#   1. 终端字符画二维码扫不出来 —— 字符格有字距行距，每个码点之间必然有缝，
#      扫码器看到的是"被描边的棋盘"。
#   2. feh + X 能显示，但要装 xorg-server，为一张图付整个 X 不值得，已删。
#   3. lvgl 直接写 /dev/fb0，不依赖 X。它必须独占一个没人写的 VT：向导在 tty1，
#      所以这里切到 tty9，扫完再切回来。
#
# 退出码：0 = 已登录，1 = 未登录/超时。
set -u
# 与 /usr/local/bin/doubao 同一套运行根；这里再钉一次，免得被别处的 HOME 带偏。
export HOME=/run/doubao XDG_DATA_HOME=/run/doubao/.local/share
export XDG_CONFIG_HOME=/run/doubao/.config XDG_CACHE_HOME=/run/doubao/.cache
mkdir -p "$XDG_DATA_HOME" "$XDG_CONFIG_HOME" "$XDG_CACHE_HOME" 2>/dev/null || true
RUN=/run/dorch
SYNC=/run/ventoy/DORCH
mkdir -p "$RUN"
# 日志一律先落 tmpfs。别信 `[ -w "$SYNC" ]`：ventoy 盘是 ro 挂载时，root 的 access(W_OK)
# 照样返回"可写"，日志会被重定向到一个 EROFS 路径然后静默丢掉（踩过，整轮只剩一条 cli-status）。
LOG=$RUN/qr.log
trap 'cp -f "$LOG" "$SYNC/qr.log" 2>/dev/null || true' EXIT

# 上屏白名单（唯一出口）。别处不要再拼过滤管道，规则只活在 ui-filter.sh 里。
if [ -f "$SYNC/ui-filter.sh" ]; then
  . "$SYNC/ui-filter.sh"
elif [ -f "$(dirname "$0")/ui-filter.sh" ]; then
  . "$(dirname "$0")/ui-filter.sh"
else
  # 没有过滤器时宁可不刷屏：只放行我们自己写的那一种行。
  dorch_ui_filter() { grep -aE '^\[[0-9][0-9]:[0-9][0-9]:[0-9][0-9]\] |^!! '; }
fi

QR=/tmp/qr.png
CLI_PKG="@bytedance/doubao-cli"
CLI_PIN="${DOUBAO_CLI_PIN:-2.40.2}"
# 与 dsh 同一套做法：绑国内镜像（live 里 registry.npmjs.org 实测 000），
# 装进 tmpfs 前缀，不污染镜像；运行壳按前缀路径 exec node。
REG="${DOUBAO_NPM_REGISTRY:-https://registry.npmmirror.com}"
PREF=/run/doubao
CLI_RUN="$PREF/lib/node_modules/@bytedance/doubao-cli/scripts/run.cjs"

# 运行壳始终指向当前前缀里的 CLI：boot.sh 里那份是开机版，这里再钉一次，
# 免得前缀换了（/run/doubao）壳还指着旧路径。
# 只会写"准备/登录"两页的脚本，也需要能说一句"这一步跳过了"。
# 不引入依赖：prog 页就认三个文件。
ui_note() {
  printf '%s' "$1" > "$RUN/ui-title"
  printf '%s' "$2" > "$RUN/ui-sub"
  printf '%s' "${3:-0}" > "$RUN/ui-pct"
  printf '%s' "" > "$RUN/ui-line"
  printf '%s' "$(printf '%02d / %02d' 3 10)" > "$RUN/ui-step"
  printf 'prog' > "$RUN/ui-page"
}

write_wrapper() {
  cat > /usr/local/bin/doubao <<'W'
#!/bin/sh
export HOME=/run/doubao
export XDG_DATA_HOME=/run/doubao/.local/share
export XDG_CONFIG_HOME=/run/doubao/.config
export XDG_CACHE_HOME=/run/doubao/.cache
exec node /run/doubao/lib/node_modules/@bytedance/doubao-cli/scripts/run.cjs "$@"
W
  chmod 755 /usr/local/bin/doubao 2>/dev/null || true
}
write_wrapper

cli_status() { printf '%s\n%s\n' "$1" "$2" > "$RUN/cli-status.txt" 2>/dev/null || true; }
# 版本策略里的提示走日志（TTY 不给字，日志留给回看）；不定义会 command not found。
info() { printf '[%s] %s\n' "$(date +%T)" "$*" >> "$LOG"; }

# 全程瀑布流：任何一条命令跑起来，用户都能在界面上看到它在说什么。
#
# 三条都实测踩过，所以这里是这个形状：
#   1. 安装/下载阶段日志 99% 是进度条（`[####----] 45%`、`Total ( 12/158)`）。
#      不过滤它们，每 0.5 秒就是把 14 行换成 14 行碎片 —— 用户看到的正是
#      "瀑布流总被打断"。
#      过滤规则已从黑名单改成白名单，抽到 ui-filter.sh，单测在 tests/test_ui_filter.sh：
#      只放行明确认识的形状（我方带时间戳的行、!! 错误行、npm 安装汇总、
#      QR_IMAGE 契约行、几个已知状态句），其余一律不上屏。
#   2. `> "$RUN/ui-stream"` 是先截断再写，界面 120ms 轮询一次，撞上截断窗口
#      就整块空白再回来。改成写临时文件再 mv（同一文件系统上是原子的）。
#   3. 滤完可能是空的（纯下载阶段没有一句人话）。空就保留上一屏，不写空文件。
stream_lines() {
  local tmp="$RUN/.ui-stream.$$" out
  out=$(tail -c 20000 "$LOG" 2>/dev/null | tr '\r' '\n' \
    | dorch_ui_filter \
    | tail -n 14)
  [ -n "$out" ] || return 0
  [ "$out" = "$(cat "$RUN/ui-stream" 2>/dev/null)" ] && return 0
  printf '%s\n' "$out" > "$tmp" 2>/dev/null && mv -f "$tmp" "$RUN/ui-stream" 2>/dev/null || rm -f "$tmp"
  return 0
}

start_pump() {
  [ -f "$PREF/.pump" ] && return 0
  : > "$PREF/.pump"
  ( while [ -f "$PREF/.pump" ]; do
      stream_lines
      sleep 0.5
    done ) &
  echo $! > "$PREF/.pump.pid"
}
# 泵必须跟着脚本一起死。以前只在"扫码成功"那条路上调 stop_pump，别的出口
# （没装到 CLI、超时、already signed in）都漏了：父进程退出后子 shell 被 init 收养，
# 继续每 0.5 秒把 qr.log 贴到 ui-stream —— 表现就是"起草方案那页不断闪回 installing npm"。
# 那个泵写的是登录期的日志，跟当前这屏毫无关系，而且它比向导写得勤，永远盖住向导。
stop_pump() {
  rm -f "$PREF/.pump"
  if [ -f "$PREF/.pump.pid" ]; then
    kill "$(cat "$PREF/.pump.pid" 2>/dev/null)" 2>/dev/null || true
    rm -f "$PREF/.pump.pid"
  fi
  return 0
}
trap 'stop_pump' EXIT INT TERM HUP

ensure_node() {
  # Arch 把 npm 单独成包：只看 node 会误判，必须两个都在。
  command -v node >/dev/null 2>&1 && command -v npm >/dev/null 2>&1 && return 0
  cli_status 8 "安装 node 运行时"
  start_pump
  echo "[$(date +%T)] node/npm missing; pacman -S nodejs npm" >> "$LOG"
  # 开机这一秒最容易翻车：prepare 可能还攥着 pacman 锁，镜像源的 db 也可能刚好在刷。
  # 失败就等一下再来，三次都不成才认账。
  local i j
  for i in 1 2 3; do
    for j in $(seq 1 20); do [ -f /var/lib/pacman/db.lck ] || break; sleep 2; done
    if pacman -Sy --noconfirm --needed nodejs npm >> "$LOG" 2>&1; then break; fi
    echo "[$(date +%T)] pacman nodejs/npm try $i failed" >> "$LOG"
    sleep 5
  done
  command -v node >/dev/null 2>&1 && command -v npm >/dev/null 2>&1
}

# 装不上不能假装没事 —— 返回 5，由向导明确报错并指出另一条通道。

# ---- 版本策略：跟随 latest，但先验后用，坏了回落到钉住的版本 -------------
# 钉死版本会一年不更新，跟随 latest 又可能撞上刚发坏的上游版本。折中：
# 查 registry 的 latest → 太新（<2 小时）就不用 → 装完自检 → 不行回退 CLI_PIN。
CLI_WANT="$CLI_PIN"
CLI_USED=""

pick_cli_version() {
  local latest age pub
  latest=$(timeout 25 npm view "$CLI_PKG" version --registry="$REG" 2>/dev/null | tail -1)
  case "$latest" in [0-9]*) : ;; *) latest="" ;; esac
  if [ -z "$latest" ] || [ "$latest" = "$CLI_PIN" ]; then
    CLI_WANT=$CLI_PIN
    info "registry says: keep $CLI_PIN"
    return 0
  fi
  pub=$(timeout 25 npm view "$CLI_PKG" time --json --registry="$REG" 2>/dev/null \
        | python3 -c 'import json,sys;d=json.load(sys.stdin);print(d.get(sys.argv[1],""))' "$latest" 2>/dev/null)
  if [ -n "$pub" ]; then
    age=$(python3 - "$pub" <<'PY' 2>/dev/null || echo 999999
import sys, datetime
t = datetime.datetime.fromisoformat(sys.argv[1].replace("Z", "+00:00"))
now = datetime.datetime.now(datetime.timezone.utc)
print(int((now - t).total_seconds()))
PY
)
    if [ "${age:-999999}" -lt 7200 ]; then
      CLI_WANT=$CLI_PIN
      info "latest $latest is too fresh (${age}s); keep $CLI_PIN"
      return 0
    fi
  fi
  CLI_WANT=$latest
  info "registry latest = $latest (pin $CLI_PIN)"
}

# 装完必须自检：CLI 能报版本，且 auth status 有可解析的结论（登录/未登录/不可用都算通过）。
cli_selfcheck() {
  local out
  timeout 30 doubao --version >>"$LOG" 2>&1 || return 1
  out=$(timeout 30 doubao auth status 2>&1) || true
  printf '%s\n' "$out" >>"$LOG"
  case "$out" in
    *"用户 ID"*|*login_required*|*auth_unavailable*) return 0 ;;
  esac
  return 1
}

cli_install() {  # 版本 -> 0 成功
  local ver=$1
  echo "[$(date +%T)] npm i -g $CLI_PKG@$ver" >> "$LOG"
  # npm 新版默认拦 postinstall，而这个包的运行时（244M）正是靠 postinstall 下的。
  timeout 600 npm i -g --allow-scripts="$CLI_PKG" "$CLI_PKG@$ver" >> "$LOG" 2>&1 || \
    timeout 600 npm i -g "$CLI_PKG@$ver" >> "$LOG" 2>&1 || true
  if [ ! -e "$RT_DIR" ] && [ -f "$PKG_DIR/scripts/install.cjs" ]; then
    HOME="$HOME" XDG_DATA_HOME="$XDG_DATA_HOME" XDG_CONFIG_HOME="$XDG_CONFIG_HOME" \
      timeout 900 node "$PKG_DIR/scripts/install.cjs" >> "$LOG" 2>&1 || true
  fi
  cli_selfcheck
}

RT_DIR="$XDG_DATA_HOME/doubao_cli/app/current"   # 真运行时（244M）；只有 run.cjs 是空壳
PKG_DIR="$PREF/lib/node_modules/@bytedance/doubao-cli"

ensure_cli() {
  if [ -f "$CLI_RUN" ] && [ -e "$RT_DIR" ]; then cli_status 100 "CLI 已在本机"; return 0; fi
  ensure_node || { echo "[$(date +%T)] node install failed" >> "$LOG"; return 5; }

  cli_status 25 "检查网络（$REG）"
  if ! curl -4 -sfI --max-time 15 "$REG/" >/dev/null 2>&1; then
    echo "[$(date +%T)] registry unreachable: $REG" >> "$LOG"
    return 5
  fi

  export npm_config_registry="$REG"
  export npm_config_prefix="$PREF"
  export npm_config_cache="$PREF/npm-cache"
  export npm_config_audit=false npm_config_fund=false
  mkdir -p "$PREF" 2>/dev/null || true

  cli_status 40 "从 npm 拉取 $CLI_PKG@$CLI_PIN（约 244M）"
  # npm 在装什么、多快、还要多久，用户都该看见。只有"包大小"没有速度和 ETA
  # 等于让他在一个不动条前面猜。算法：每 0.5s 量一次已落盘字节数，取差值算速度，
  # 总量按 244M 估，ETA = 剩余/速度。
  EXPECT_MB=244
  # 只量运行时目录（244M 那个）。以前量整个 $PREF：npm 的临时缓存、解包目录、
  # 运行时全都在里面，数字一路涨到 300、500/244，等于骗人。
  RT_SIZE_DIR="$XDG_DATA_HOME/doubao_cli"
  start_pump
  : > "$PREF/.npm-run"
  ( prev=0; while [ -f "$PREF/.npm-run" ]; do
      cur=$(du -sm "$RT_SIZE_DIR" 2>/dev/null | awk '{print $1}')
      cur=${cur:-0}
      rate=$(( (cur - prev) * 2 ))          # MB/s（0.5s 一次，×2 折成每秒）
      [ "$rate" -lt 0 ] && rate=0
      prev=$cur
      [ "$cur" -gt "$EXPECT_MB" ] && cur=$EXPECT_MB
      pct=$(( cur * 100 / EXPECT_MB )); [ "$pct" -gt 99 ] && pct=99
      if [ "$rate" -gt 0 ]; then
        eta=$(( (EXPECT_MB - cur) / rate ))
        eta_s="$((eta / 60)) 分 $((eta % 60)) 秒"
        cli_status "$pct" "已下载 ${cur} / ${EXPECT_MB} MB · ${rate} MB/s · 剩约 ${eta_s}"
      else
        cli_status "$pct" "已下载 ${cur} / ${EXPECT_MB} MB · 正在解析依赖"
      fi
      stream_lines
      sleep 0.5
    done ) &
  echo "[$(date +%T)] registry=$REG prefix=$PREF" >> "$LOG"
  pick_cli_version
  cli_status 92 "安装 $CLI_PKG@$CLI_WANT"
  if cli_install "$CLI_WANT"; then
    CLI_USED=$CLI_WANT
  elif [ "$CLI_WANT" != "$CLI_PIN" ]; then
    # 最新的装上了但自检不过：退回钉住的版本，界面上说明白
    info "CLI $CLI_WANT failed self-check; falling back to $CLI_PIN"
    cli_status 94 "最新版没通过自检，回退 $CLI_PIN"
    cli_install "$CLI_PIN" && CLI_USED=$CLI_PIN
  fi
  if [ -n "$CLI_USED" ]; then
    printf '%s\n' "$CLI_USED" > "$RUN/cli-version.txt" 2>/dev/null || true
    echo "[$(date +%T)] CLI in use: $CLI_USED" >> "$LOG"
  fi

  rm -f "$PREF/.npm-run"
  if [ -f "$CLI_RUN" ] && [ -e "$RT_DIR" ]; then
    cli_status 90 "校验安装（doubao --version）"
    timeout 30 doubao --version >> "$LOG" 2>&1 || true
    cli_status 100 "CLI 就绪"
    return 0
  fi
  echo "[$(date +%T)] npm install failed; tail:" >> "$LOG"
  tail -5 "$LOG" >> "$LOG" 2>/dev/null || true
  return 5
}

rm -f "$QR" /tmp/qr.txt

# 独占 tty9。chvt 不带参数地"切到一个空 VT"是 lvgl 能画的前提：
# tty1 有 fbcon 在写，两边抢同一个 framebuffer 只会闪。
# 页面文件名必须显式写成本屏：UI 每 120ms 读一次这个文件，若还留着上一屏的
# "entry"，它会立刻把登录页重画回选择页 —— 表现就是"扫码页一闪而过又弹回去"。
cli_status 0 "准备中"
printf 'install' > "$RUN/ui-page"
# UI 从 entry 阶段就由向导拉起，全程存活：这里不再起停它，也不切回 tty1，
# 否则用户会看见命令行。只有在它意外死掉时补一个。
if ! pgrep -x dorch-ui >/dev/null 2>&1; then
  chvt 9 2>/dev/null || true
  sleep 0.5
  setsid /usr/local/bin/dorch-ui >>"$LOG" 2>&1 </dev/null &
fi
UIPID=""          # 本脚本不拥有 UI 生命周期
sleep 0.5

# 先把页面亮起来（用户看到的是"等待生成二维码"），再去拉 CLI：
# 安装要几十秒，黑屏等三十秒比装着更难受。
if ! ensure_cli; then
  # 不跳过：这条通道的二维码就是 CLI 出的，没有 CLI 就没有登录，没有登录就没有方案。
  # 静默退回"照常安装"是在骗人 —— 装出来的是一台不会说话的机器。
  printf 'fail\n' > "$RUN/qr-status.txt" 2>/dev/null || true
  echo "[$(date +%T)] CLI unavailable; sign-in is required, stopping" >> "$LOG"
  ui_note "拉不到 CLI" "这条通道要先装好 CLI 才能出二维码。检查网络和镜像源后重试；不想扫码就走「手动 archinstall」。" 0
  exit 5
fi

# CLI 就绪：这时才切到扫码页
cli_status 100 "CLI 就绪"
# 已经登录过（live 里扫过一次、重跑向导）：别再拉二维码 —— CLI 不会再出码，
# 只会打一句"登录成功"，屏幕就一直停在"等待生成二维码"（用户反馈的原话）。
if timeout 15 doubao auth status 2>&1 | grep -q '用户 ID'; then
  printf 'ok\n' > "$RUN/ui-login" 2>/dev/null || true
  printf 'login' > "$RUN/ui-page"
  echo "[$(date +%T)] already signed in; no QR" >> "$LOG"
  printf '\n  Already signed in.\n\n'
  sleep 2
  exit 0
fi
printf 'login' > "$RUN/ui-page"
sleep 1

# 同一时刻只允许一个登录实例：两路同时 login 会互相清 qr.png，
# 屏幕上就出现"扫码页一闪而过"那种怪相。
exec 9>"$RUN/login.lock"
if ! flock -n 9; then
  echo "[$(date +%T)] another login.sh holds the lock; exit" >> "$LOG"
  exit 1
fi

pkill -f 'doubao login' 2>/dev/null || true
sleep 1
# 2.41.1 起 `login --qr=png` 只在真 tty 上才打 QR_IMAGE= 那行：没有 pty 时
# 它一声不响地跑完，屏幕就卡在"准备 CLI"上没有码（实测：setsid+重定向 → 空输出）。
# 所以套一层 script(1) 给个 pty，输出照样落到 /tmp/qr.txt 给下面解析。
setsid script -qfc 'doubao login --qr=png' /tmp/qr.pty > /tmp/qr.txt 2>&1 </dev/null &

{
  echo "t=$(date +%T) PATH=$PATH"
  echo "which=$(command -v doubao)"
  echo "version=$(timeout 20 doubao --version 2>&1 | head -1)"
} > "$RUN/qr-cli.txt" 2>&1

# 二维码会过期换新：CLI 每换一张就往 /tmp/qr.txt 再打一行 png 路径。
# 以前只复制第一张，屏幕上一直是死码，用户拿旧码扫必然失败。
# 判"换没换"看内容签名，不看路径：CLI 既可能换一个新 scoped 目录，
# 也可能原地重写同一个文件，两种都得跟上。
sig=""; shown=0
for _ in $(seq 1 300); do
  pgrep -f 'doubao login' >/dev/null 2>&1 || pgrep -f 'script -qfc' >/dev/null 2>&1 || break
  new=$(tr '\r' '\n' < /tmp/qr.txt 2>/dev/null | grep -oE '/[^[:space:]]+\.png' | tail -1)
  if [ -n "$new" ] && [ -f "$new" ]; then
    cur=$(stat -c '%n %s %Y' "$new" 2>/dev/null)
    if [ -n "$cur" ] && [ "$cur" != "$sig" ]; then
      cp -f "$new" "$QR"
      printf 'qr\n' > "$RUN/ui-login" 2>/dev/null || true
      sig=$cur; shown=$((shown + 1))
      echo "[$(date +%T)] qr#$shown $(basename "$new") -> $QR ($(stat -c%s "$QR" 2>/dev/null) bytes) sig=$cur" >> "$LOG"
    fi
  fi
  sleep 1
done

{ echo "--- cli output ---"; head -20 /tmp/qr.txt 2>&1; } >> "$RUN/qr-cli.txt" 2>&1
[ "$shown" -gt 0 ] || echo "[$(date +%T)] no qr png; cli said: $(head -3 /tmp/qr.txt | tr '\n' ' ')" >> "$LOG"

# 屏幕不交还 tty1：扫码完接着是探硬件/选盘，都在 lvgl 上。
[ -n "$UIPID" ] && kill "$UIPID" 2>/dev/null

if timeout 15 doubao auth status 2>&1 | grep -q '用户 ID'; then
  # 先写"已登录"再删图：顺序反了，界面会先退回"等待生成二维码"，
  # 用户以为没扫上（实测就是这样，屏幕来回闪，扫完也没人告诉他成功了）。
  printf 'ok\n' > "$RUN/ui-login" 2>/dev/null || true
  rm -f "$QR"
  printf '\n  Signed in. Continuing...\n\n'
  # 让这屏"已登录"停一下，别一闪就跳下一页
  sleep 3
  exit 0
fi
printf 'fail\n' > "$RUN/ui-login" 2>/dev/null || true
rm -f "$QR"
printf '\n  Not signed in yet.\n\n'
exit 1
