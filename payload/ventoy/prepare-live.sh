#!/bin/bash
# 双语契约：TTY/日志一律英文（内核控制台无 CJK 字形，中文全变 ?）。
export LANG=C.UTF-8 LC_MESSAGES=C.UTF-8 LC_ALL=
# qorch · live 侧准备（由 qorch-console.service 的 ExecStartPre 调用）
#
# 两件事：
#   1. 等网络真的通（systemd.run 阶段 DNS 还没起来，boot.sh 里装不了包）
#   2. 装 qrencode + freetype2 —— qoderclicn 是原生二进制，不再需要 nodejs/npm
# 日志写 /run/qorch/prepare.log，也在 Ventoy 盘留一份便于宿主取证。
# 所有下载（源索引、依赖包）期间实时把 已下/总量 · 速度 · 剩余时间 写到
# cli-status.txt 和 ui-stream，界面上的准备页不再是一条不动的黑盒进度条。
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
[ -f "$P/mirror.conf" ] && . "$P/mirror.conf"
if ! grep -q '^Server' /etc/pacman.d/mirrorlist 2>/dev/null; then
  if [ -n "${QORCH_PACMAN_MIRROR:-}" ]; then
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

# ---------- 下载进度展示（lvgl 准备页的 cli-status / ui-stream 契约） ----------
ui_status() { printf '%s\n%s\n' "$1" "$2" > "$RUN/cli-status.txt" 2>/dev/null || true; }
ui_stream_set() {
  local tmp="$RUN/.ui-stream.$$" ts l
  ts=$(date +%T)
  : > "$tmp" 2>/dev/null || return 0
  for l in "$@"; do printf '[%s] %s\n' "$ts" "$l" >> "$tmp"; done
  mv -f "$tmp" "$RUN/ui-stream" 2>/dev/null || rm -f "$tmp"
}
sz()  { awk -v b="${1:-0}" 'BEGIN{ b=b+0; if (b>=1048576) printf "%.1f MB", b/1048576; else printf "%.0f KB", b/1024 }'; }
rate(){ awk -v b="${1:-0}" 'BEGIN{ b=b+0; if (b>=1048576) printf "%.1f MB/s", b/1048576; else printf "%.0f KB/s", b/1024 }'; }
eta_txt() {
  local s=${1:-0}
  if [ "$s" -ge 90 ]; then printf '剩约 %d 分' $(( (s + 30) / 60 ))
  else printf '剩约 %d 秒' "$s"; fi
}
snapshot_dir() {
  find "$1" -maxdepth 1 -type f -printf '%f %s %T@\n' 2>/dev/null | sort > "$2"
}
changed_bytes() {  # dir baseline -> 相对基线新增/变化的文件大小合计（字节）
  local nowf="$RUN/.pacman-now.$$"
  find "$1" -maxdepth 1 -type f -printf '%f %s %T@\n' 2>/dev/null | sort > "$nowf"
  awk 'NR==FNR{bm[$1]=$2" "$3; next} { k=$1; if (!(k in bm) || bm[k]!=$2" "$3) sum+=$2 } END{printf "%d", sum+0}' \
    "$2" "$nowf"
  rm -f "$nowf"
}
db_total_bytes() {
  local total=0 r b
  [ -n "${QORCH_PACMAN_MIRROR:-}" ] || { printf '0'; return 0; }
  for r in $(awk '/^\[/{s=$0; gsub(/^\[|\]$/,"",s); if(s!="options") print s}' /etc/pacman.conf 2>/dev/null); do
    b=$(curl -fsIL --connect-timeout 10 --max-time 20 \
        "$QORCH_PACMAN_MIRROR/$r/os/$(uname -m)/$r.db" 2>/dev/null \
        | tr -d '\r' \
        | awk 'BEGIN{IGNORECASE=1} tolower($1)=="content-length:"{gsub(/[^0-9]/,"",$2); n=$2+0} END{printf "%d", n+0}')
    total=$(( total + ${b:-0} ))
  done
  printf '%s' "$total"
}
parse_total() {  # pacman 日志里的 "Total Download Size:  X MiB" -> 字节
  tr '\r' '\n' < "$1" 2>/dev/null | grep -E 'Total Download Size:' | tail -1 \
    | grep -oE '[0-9.]+ *(KiB|MiB|GiB)' | tail -1 \
    | awk '{v=$1+0; u=$2; if (u=="GiB") v*=1073741824; else if (u=="MiB") v*=1048576; else v*=1024; printf "%d", v}'
}

progress_sync() {
  local logf="$RUN/.pacman-sync.out" base="$RUN/.pacman-sync.base"
  local total pid t=0 got prev=0 ewma=0 d pct rem eta rc=0 line="" totsz
  snapshot_dir /var/lib/pacman/sync "$base"
  total=$(db_total_bytes)
  : > "$logf"
  LC_ALL=C pacman -Sy --noconfirm > "$logf" 2>&1 &
  pid=$!
  while kill -0 "$pid" 2>/dev/null; do
    sleep 1; t=$((t + 1))
    got=$(changed_bytes /var/lib/pacman/sync "$base")
    d=$((got - prev)); [ "$d" -lt 0 ] && d=0
    if [ "$d" -gt 0 ]; then
      if [ "$ewma" -le 0 ]; then ewma=$d; else ewma=$(( (ewma * 3 + d) / 4 )); fi
    else
      ewma=$(( ewma * 3 / 4 ))
    fi
    prev=$got
    if [ "${total:-0}" -gt 0 ]; then
      totsz=$(sz "$total")
      pct=$(( got * 100 / total )); [ "$pct" -gt 99 ] && pct=99
      if [ "$ewma" -gt 0 ]; then
        rem=$(( (total - got) / ewma )); [ "$rem" -lt 0 ] && rem=0
        eta=$(eta_txt "$rem")
      else
        rem=0; eta="计算速度…"
      fi
      ui_status $(( pct * 5 / 100 )) "同步软件源索引 · $(sz "$got")/$totsz · $(rate "$ewma") · $eta"
      line="sync repos: $(sz "$got")/$totsz ($pct%) · $(rate "$ewma") · ETA ${rem}s"
    else
      totsz="大小未知"
      ui_status 1 "同步软件源索引 · 已收 $(sz "$got") · $(rate "$ewma")"
      line="sync repos: received $(sz "$got") · $(rate "$ewma")"
      eta="大小未知"
    fi
    ui_stream_set "同步软件源索引（core.db / extra.db）：$(sz "$got")/$totsz" \
                  "速度 $(rate "$ewma") · $eta · 已用 ${t} 秒" \
                  "来源 ${QORCH_PACMAN_MIRROR:-镜像}"
    [ $((t % 5)) -eq 0 ] && echo "[$(date +%T)] $line"
  done
  wait "$pid"; rc=$?
  echo "[$(date +%T)] sync repos exit $rc after ${t}s"
  cat "$logf" >> "$LOG" 2>/dev/null || true
  rm -f "$logf" "$base"
  return $rc
}

progress_pkg() {
  local need="$1"
  local logf="$RUN/.pacman-pkg.out" base="$RUN/.pacman-pkg.base"
  local pid t=0 got prev=0 ewma=0 d pct total=0 rem eta rc=0 phase line="" names=""
  names=$(printf '%s' "$need" | tr ' ' '/')
  snapshot_dir /var/cache/pacman/pkg "$base"
  : > "$logf"
  LC_ALL=C pacman -S --noconfirm --needed $need > "$logf" 2>&1 &
  pid=$!
  while kill -0 "$pid" 2>/dev/null; do
    sleep 1; t=$((t + 1))
    total=$(parse_total "$logf"); total=${total:-0}
    got=$(changed_bytes /var/cache/pacman/pkg "$base")
    d=$((got - prev)); [ "$d" -lt 0 ] && d=0
    if [ "$d" -gt 0 ]; then
      if [ "$ewma" -le 0 ]; then ewma=$d; else ewma=$(( (ewma * 3 + d) / 4 )); fi
    else
      ewma=$(( ewma * 3 / 4 ))
    fi
    prev=$got
    if grep -qE 'checking keyring|checking package integrity|loading package files|Processing package changes|installing |:: Running post-transaction' "$logf" 2>/dev/null; then
      phase=install
    elif grep -qE 'Retrieving packages|downloading\.\.\.' "$logf" 2>/dev/null; then
      phase=dl
    else
      phase=resolve
    fi
    case "$phase" in
      resolve)
        ui_status 10 "解析依赖 $names · 计算下载大小…"
        ui_stream_set "安装依赖：$names（含自动依赖）" \
                      "来源 ${QORCH_PACMAN_MIRROR:-镜像} · 正在解析依赖与下载大小"
        line="deps resolve: $names"
        ;;
      dl)
        if [ "$total" -gt 0 ]; then
          pct=$(( got * 100 / total )); [ "$pct" -gt 99 ] && pct=99
          if [ "$ewma" -gt 0 ]; then
            rem=$(( (total - got) / ewma )); [ "$rem" -lt 0 ] && rem=0
            eta=$(eta_txt "$rem")
          else
            rem=0; eta="计算速度…"
          fi
          ui_status $(( 10 + pct * 70 / 100 )) "下载依赖 $names · $(sz "$got")/$(sz "$total") · $(rate "$ewma") · $eta"
          ui_stream_set "下载依赖：$names（含自动依赖）· $(sz "$got")/$(sz "$total")" \
                        "速度 $(rate "$ewma") · $eta · 已用 ${t} 秒" \
                        "来源 ${QORCH_PACMAN_MIRROR:-镜像} · 下载完自动校验并安装"
          line="deps download: $(sz "$got")/$(sz "$total") ($pct%) · $(rate "$ewma") · ETA ${rem}s"
        else
          ui_status 10 "下载依赖 $names · 已下 $(sz "$got") · $(rate "$ewma") · 计算大小…"
          ui_stream_set "下载依赖：$names（含自动依赖）· 已下 $(sz "$got") · $(rate "$ewma")" \
                        "来源 ${QORCH_PACMAN_MIRROR:-镜像}"
          line="deps download: $(sz "$got") · $(rate "$ewma")"
        fi
        ;;
      install)
        ui_status 88 "安装依赖 $names · 已下载 $(sz "$got") · 校验并解包中"
        ui_stream_set "依赖下载完成：$(sz "$got") · 正在校验签名、解包并安装" \
                      "已用 ${t} 秒 · $names"
        line="deps install: downloaded $(sz "$got") after ${t}s"
        ;;
    esac
    [ $((t % 5)) -eq 0 ] && echo "[$(date +%T)] $line"
  done
  wait "$pid"; rc=$?
  echo "[$(date +%T)] dependency install exit $rc after ${t}s"
  cat "$logf" >> "$LOG" 2>/dev/null || true
  rm -f "$logf" "$base"
  return $rc
}

# 依赖只有两样：
#   qrencode  —— login.sh / firstboot-login 把 qoderclicn 的 device URL 画成 PNG；
#                qoderclicn 自己是静态大二进制，不需要 nodejs/npm。
#   freetype2 —— qorch-ui 动态链它；中文字体盘上自带，不从包里装
#                （避免与 wqy-microhei 包冲突回滚整个事务）。
# dialog / python-pillow / xorg+xterm / xorg-xwininfo / feh / ttf-dejavu 随 X 方案一起删了。
need=""
command -v qrencode >/dev/null 2>&1 || need="$need qrencode"
[ -f /usr/lib/libfreetype.so.6 ] || need="$need freetype2"
[ -f /usr/local/share/fonts/qorch/wqy-microhei.ttc ] || echo "!! font missing: /usr/local/share/fonts/qorch/wqy-microhei.ttc"
if [ -n "$need" ]; then
  printf '正在准备安装环境' > "$RUN/ui-title"
  printf '下载 live 运行所需的软件源索引和依赖（qrencode / freetype2）。' > "$RUN/ui-sub"
  printf '00 / 13' > "$RUN/ui-step"
  printf 'install' > "$RUN/ui-page"
  : > "$RUN/ui-stream" 2>/dev/null || true
  ui_status 0 "同步软件源索引 · 准备连接…"
  echo "[$(date +%T)] need packages:$need"
  progress_sync || echo "!! repo sync failed (continuing with existing databases)"
  progress_pkg "$need" || echo "!! dependency install failed (qrencode / freetype2)"
  if command -v qrencode >/dev/null 2>&1 && [ -f /usr/lib/libfreetype.so.6 ]; then
    ui_status 100 "live 依赖就绪"
    ui_stream_set "依赖就绪：$(qrencode --version 2>/dev/null | head -1)" \
                  "接下来打开登录页，扫码后现场下载 qoderclicn"
  else
    ui_status "fail" "依赖没装上（qrencode / freetype2）"
  fi
  # 向导随后会覆盖页面；在它开始前把启动页还回去，避免停在一个已完成的准备页。
  [ "$(cat "$RUN/ui-page" 2>/dev/null)" = install ] && printf 'boot' > "$RUN/ui-page"
else
  echo "deps already present: qrencode + freetype2"
fi
qrencode --version 2>/dev/null | head -1 | sed 's/^/qrencode: /'

cp -f "$LOG" "$P/prepare.log" 2>/dev/null || true
echo "=== prepare done ==="
