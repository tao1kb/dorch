#!/bin/bash
# stage_bundle 的"产物契约"单测：必需项吞错必须留下证据，可选增强才允许 || true。
#
# 背景（评审 2026-12-23）：qorch-wizard 里 `|| true` 58 处，install/cp/chown 大面积
# 静默；界面照样显示"装好了"。这里钉两条底线：
#   1) need_fail/need_file/need_run 真的会上屏、把 BUNDLE_OK 置 0、写 last-error.txt
#   2) 代码层面：必需产物的 install 不再带 `|| true`，chown 只剩收口那一处
set -u
R="$(cd "$(dirname "$0")/.." && pwd)"
W="$R/profile/airootfs/usr/local/bin/qorch-wizard"
[ -f "$W" ] || { echo "找不到 qorch-wizard"; exit 1; }

pass=0; fail=0
# 向导会定义 ok/warn/bad，计数器不能用这些名字
ck() { pass=$((pass+1)); }
ng() { fail=$((fail+1)); echo "失败: $*"; }

T=$(mktemp -d /tmp/qorch-bundle-test.XXXXXX)
trap 'rm -rf "$T"' EXIT
export QORCH_RUN_DIR="$T/run" QORCH_WIZARD_SOURCE_ONLY=1 HOME="$T/home"
mkdir -p "$QORCH_RUN_DIR" "$HOME"
# shellcheck disable=SC1090
. "$W" >/dev/null 2>&1

echo "stage_bundle 产物契约"

# 1) 缺必需产物：屏幕有字、状态置 0、last-error 有据可查
BUNDLE_OK=1; BUNDLE_MISSING=()
need_file "probe.sh" "$T/definitely-not-here" > "$T/out" 2>&1
out=$(cat "$T/out")
[ "$BUNDLE_OK" = 0 ] && ck || ng "need_file 没把 BUNDLE_OK 置 0"
case "$out" in *"missing probe.sh"*) ck ;; *) ng "屏幕上没提示缺 probe.sh：$out" ;; esac
grep -q 'bundle-missing probe.sh' "$QORCH_RUN_DIR/last-error.txt" 2>/dev/null && ck \
  || ng "last-error.txt 里没有 bundle-missing 记录"

# 2) 必需动作失败（命令返回非零）也要记，而不是静默
BUNDLE_OK=1; BUNDLE_MISSING=()
need_run "false-step" false >/dev/null 2>&1
[ "$BUNDLE_OK" = 0 ] && ck || ng "need_run 失败没有置 BUNDLE_OK=0"
grep -q 'bundle-missing false-step' "$QORCH_RUN_DIR/last-error.txt" 2>/dev/null && ck \
  || ng "need_run 失败没进 last-error.txt"

# 3) 成功的必需动作不许误报
BUNDLE_OK=1; BUNDLE_MISSING=()
need_run "true-step" true >/dev/null 2>&1
need_file "probe.sh" "$QORCH_RUN_DIR/wizard.log"
[ "$BUNDLE_OK" = 1 ] && ck || ng "正常产物被误判成缺失"

# 4) 代码层面：必需产物的落地不再带 `|| true`
grep -q 'install -Dm755 /usr/local/lib/qorch/probe.sh.*|| true' "$W" \
  && ng "probe.sh 仍带 || true" || ck
grep -q 'install -Dm755 "$PV"/qoderclicn-shim.*|| true' "$W" \
  && ng "qoderclicn-shim 仍带 || true" || ck
grep -q 'install -Dm644 "$PV"/qorch-ui.service.*|| true' "$W" \
  && ng "qorch-ui.service 仍带 || true" || ck

# 5) chown 只剩"属主收口"那两处（家目录 + CLI 运行时），且都在末尾一起做
n=$(grep -c '^\s*chown -R 1000:1000' "$W")
[ "$n" = 2 ] && ck || ng "chown -R 应只剩 2 处收口，实际 $n 处"
grep -q 'chown 1000:1000 "\$ROOTM\$USERH/.local"' "$W" \
  && ng "还留着分散的 chown .local" || ck
line_chown=$(grep -n '^\s*chown -R 1000:1000 "\$ROOTM\$USERH"' "$W" | cut -d: -f1)
line_sync=$(grep -n '^  sync$' "$W" | tail -1 | cut -d: -f1)
[ -n "$line_chown" ] && [ -n "$line_sync" ] && [ "$line_chown" -lt "$line_sync" ] && ck \
  || ng "家目录 chown 不在收尾 sync 之前（时机又错了）"

# 6) 挂载失败不再是"warn 一句就 return 0"（那样主流程照样打 DONE）
grep -q 'mount failed, skipped' "$W" && ng "挂载失败仍是静默跳过" || ck
grep -q 'need_fail "stage_bundle:mount"' "$W" && ck || ng "挂载失败没进 last-error 契约"

# 7) 收尾探针真的存在：脚本里要有 probe: 前缀的核对
grep -q 'need_file "probe:\$f"' "$W" && ck || ng "收尾探针没按路径逐个核对"

printf '产物契约单测：%d 通过，%d 失败\n' "$pass" "$fail"
[ "$fail" -eq 0 ]