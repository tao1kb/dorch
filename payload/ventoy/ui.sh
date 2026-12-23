#!/usr/bin/env bash
# qorch · 终端 UI 组件（MUJI 取向，见 docs/brand.md）
# 被 qorch-wizard source。终端能力自适应：xterm 用 256 色，VT 退到 16 色。

case "${TERM:-}" in
  xterm*|screen*|tmux*|alacritty*|*-256color)
    UI_INK=$'\033[38;5;236m'; UI_MID=$'\033[38;5;240m'
    UI_MUTE=$'\033[38;5;246m'; UI_RED=$'\033[38;5;88m' ;;
  *)
    UI_INK=$'\033[90m'; UI_MID=$'\033[37m'
    UI_MUTE=$'\033[90m'; UI_RED=$'\033[31m' ;;
esac
UI_Z=$'\033[0m'
PBW=${PBW:-22}; LW=${LW:-26}; RW=${RW:-12}

# ---------------------------------------------------------------- 进度条
_ui_bar() {
  local pct=${1:-0} n i out=""
  [ "$pct" -lt 0 ] && pct=0; [ "$pct" -gt 100 ] && pct=100
  n=$((pct * PBW / 100))
  for ((i=0;i<n;i++)); do out+="█"; done
  for ((i=n;i<PBW;i++)); do out+="·"; done
  printf '%s' "$out"
}
# 单行刷新（同一行用 \r 覆盖，宽度必须 <= 72，否则 80 列终端会叠行）
prow() {
  printf '\r  %s%-*.*s%s [%s%s%s] %3d%%  %s%-*.*s%s\033[K' \
    "$UI_INK" $LW $LW "$1" "$UI_Z" "$UI_MID" "$(_ui_bar "$2")" "$UI_Z" "$2" \
    "$UI_MUTE" $RW $RW "${3:-}" "$UI_Z"
}
pdone() { printf '\n'; }
pfin() {
  printf '\r  %s%-*.*s%s [%s%s%s] 100%%  %s%s%s\033[K\n' \
    "$UI_INK" $LW $LW "$1" "$UI_Z" "$UI_MID" "$(_ui_bar 100)" "$UI_Z" \
    "$UI_MUTE" "$RW" "$RW" "${2:-}" "$UI_Z"
}

# ---------------------------------------------------------------- 底栏遥测
# 最左边两个字符每 tick 换形状：它不动，就是机器死了。
_ui_net() { cat /sys/class/net/*/statistics/${1}_bytes 2>/dev/null | awk '{s+=$1} END{print s+0}'; }
_ui_io()  { awk '{s+=$3+$7} END{print s+0}' /sys/block/*/stat 2>/dev/null; }
_ui_mem() { awk '/MemTotal/{t=$2} /MemAvailable/{a=$2} END{printf "%.1f %.1f %d", (t-a)/1048576, t/1048576, 100*(t-a)/t}' /proc/meminfo; }

sb_init() {
  SB_T0=$(date +%s); SB_BEAT=0
  SB_ROW=$(stty size 2>/dev/null | awk '{print $1}'); SB_ROW=${SB_ROW:-24}
  read -r _ u n s i w _ _ _ _ < /proc/stat
  SB_CT=$((u+n+s+i+w)); SB_CI=$((i+w))
  SB_RX=$(_ui_net rx_bytes); SB_W=$(_ui_io)
  SB_ENABLED=1
}

sb_tick() {
  [ "${SB_ENABLED:-0}" = 1 ] || return 0
  read -r _ u n s i w _ _ _ _ < /proc/stat
  local ct=$((u+n+s+i+w)) ci=$((i+w))
  local dt=$((ct - SB_CT)) di=$((ci - SB_CI))
  [ $dt -le 0 ] && dt=1
  local pct=$(( (100 * (dt - di)) / dt ))
  SB_CT=$ct; SB_CI=$ci

  set -- $(_ui_mem); local m1=$1 m2=$2 mpct=$3
  local rx now_w
  rx=$(_ui_net rx_bytes); now_w=$(_ui_io)
  local d_rx=$(( (rx - SB_RX) / 1024 ))
  local d_w=$(( (now_w - SB_W) * 512 / 1048576 ))
  SB_RX=$rx; SB_W=$now_w

  local up=$(( $(date +%s) - SB_T0 )) upf
  printf -v upf "%02d:%02d:%02d" $((up/3600)) $(((up%3600)/60)) $((up%60))

  local dot
  if [ $((SB_BEAT % 2)) -eq 0 ]; then dot="**"; else dot="++"; fi
  SB_BEAT=$((SB_BEAT + 1))

  printf '\033[s\033[%d;1H\033[K  %s%s%s %scpu%s %3d%%  %smem%s %3d%% %s/%sG  %sio%s %4d MB/s  %snet%s %5d KB/s  %sup%s %s\033[u' \
    "$SB_ROW" "$UI_RED" "$dot" "$UI_Z" \
    "$UI_MUTE" "$UI_Z" "$pct" \
    "$UI_MUTE" "$UI_Z" "$mpct" "$m1" "$m2" \
    "$UI_MUTE" "$UI_Z" "$d_w" \
    "$UI_MUTE" "$UI_Z" "$d_rx" \
    "$UI_MUTE" "$UI_Z" "$upf" >&2
}
# 注意：底栏必须写 stderr。wizard 里 pick=$(ask ...) 会捕获 stdout，
# 若遥测条写 stdout，选择结果就会被转义序列污染成 "bad answer"。
