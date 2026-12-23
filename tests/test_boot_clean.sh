#!/bin/bash
# 启动干净度契约：
#   - 不再挂 9p（payload9p），因此内核日志不再刷 9pnet_virtio no channels
#   - 不再有 debug.sh / agent.sh 宿主共享迭代钩子
#   - payload 只从 Ventoy 数据分区 /run/ventoy/QORCH 读
set -u
R="$(cd "$(dirname "$0")/.." && pwd)"
B="$R/payload/ventoy/boot.sh"
M="$R/scripts/make-ventoy-payload.sh"
pass=0; fail=0
ck() { pass=$((pass+1)); }
ng() { fail=$((fail+1)); echo "失败: $*"; }

echo "启动干净度（无 payload9p / 无调试共享）"

# 注释里可以说明为什么删掉 payload9p；运行代码里不能出现
grep -Ev '^[[:space:]]*#' "$B" | grep -qE 'payload9p|/run/payload|mount[[:space:]].*9p|debug\.sh|agent\.sh' \
  && ng "boot.sh 运行代码仍引用 9p/调试共享" || ck
grep -Ev '^[[:space:]]*#' "$B" | grep -q '^P=/run/ventoy/QORCH' \
  && ck || ng "boot.sh 未把 payload 固定在 /run/ventoy/QORCH"
grep -q 'payload: ventoy disk' "$B" && ck || ng "boot.sh 缺少 payload 来源回执"

for f in boot.sh prepare-live.sh login.sh pull-engines.sh; do
  grep -qE '^[[:space:]]*(mount[[:space:]].*9p|modprobe[[:space:]]+9p)' "$R/payload/ventoy/$f" \
    && ng "$f 仍在挂 9p" || ck
done

[ ! -e "$R/payload/ventoy/debug.sh" ] && [ ! -e "$R/payload/ventoy/agent.sh" ] \
  && ck || ng "payload/ventoy 仍有 debug.sh 或 agent.sh"
[ ! -e "$R/payload/ventoy/QORCH/debug.sh" ] && [ ! -e "$R/payload/ventoy/QORCH/agent.sh" ] \
  && ck || ng "生成的 payload 仍带 debug.sh 或 agent.sh"

# 组装脚本只能把名字放在“清理陈旧产物”里，不能复制进产物
grep -q 'mcopy.*debug\.sh' "$M" && ng "make-ventoy-payload.sh 仍复制 debug.sh" || ck
grep -q 'mcopy.*agent\.sh' "$M" && ng "make-ventoy-payload.sh 仍复制 agent.sh" || ck
grep -q '\$DST/debug\.sh\|/debug\.sh' "$M" && ck || ng "make-ventoy-payload.sh 未清理旧 debug.sh"

# 向导不再偷偷回退到 9p 产物目录
W="$R/profile/airootfs/usr/local/bin/qorch-wizard"
! grep -q '/run/payload' "$W" && ck || ng "向导仍引用 /run/payload"
! grep -q '/run/payload' "$R/payload/ventoy/QORCH/qorch-wizard" && ck || ng "生成的向导仍引用 /run/payload"

# 生成的 boot.sh 应与源码一致（避免改了源码忘了重打包）
cmp -s "$B" "$R/payload/ventoy/QORCH/boot.sh" && ck || ng "QORCH/boot.sh 不是最新源码，需重跑 make-ventoy-payload.sh"

printf '启动干净度单测：%d 通过，%d 失败\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
