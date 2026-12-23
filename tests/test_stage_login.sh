#!/bin/bash
# stage_login 单测：qoderclicn 只走扫码登录（device flow），凭据留 live tmpfs。
# 钉的口径：
#   - stage_login 先调 qorch-login，再确保 CLI 在位，最后核对登录态文件
#   - qorch-login rc=5（引擎拉不到）明确停下，不继续假装
#   - 扫码未完成 rc=1 明确报错退出
#   - qrc 成功但缺 .auth/user 必须报错，不靠退出码自欺
#   - 不再要求/读取 API Key
set -u
R="$(cd "$(dirname "$0")/.." && pwd)"
W="$R/profile/airootfs/usr/local/bin/qorch-wizard"
[ -f "$W" ] || { echo "找不到 qorch-wizard"; exit 1; }

pass=0; fail=0
ck() { pass=$((pass+1)); }
ng() { fail=$((fail+1)); echo "失败: $*"; }

T=$(mktemp -d /tmp/qorch-login-test.XXXXXX)
trap 'rm -rf "$T"' EXIT
export QORCH_RUN_DIR="$T/run" QORCH_WIZARD_SOURCE_ONLY=1 HOME="$T/home"
mkdir -p "$QORCH_RUN_DIR" "$HOME"
# shellcheck disable=SC1090
. "$W" >/dev/null 2>&1
UI_INK= UI_Z= UI_MUTE=
QODER_CFG="$T/qoder-cn"

ensure_cli() { echo ensure >> "$T/order"; return "${ENSURE_RC:-0}"; }
qorch-login() {
  echo qr >> "$T/order"
  local rc=${QR_RC:-0}
  if [ "$rc" = 0 ] && [ "${MAKE_AUTH:-1}" = 1 ]; then
    mkdir -p "$QODER_CFG/.auth"
    printf 'stub\n' > "$QODER_CFG/.auth/user"
  fi
  return "$rc"
}
reset_case() {
  : > "$T/order"
  rm -rf "$QODER_CFG"
  : > "$QORCH_RUN_DIR/wizard.log"
  unset QIANWEN_API_KEY DASHSCOPE_API_KEY
}

echo "stage_login（qoderclicn 扫码）"

grep -q 'qorch-login' "$W" && ck || ng "stage_login 没调用 qorch-login"
grep -q 'ensure_cli' "$W" && ck || ng "stage_login 没确保 CLI 在位"
grep -q 'qoder_logged_in' "$W" && ck || ng "stage_login 没核对 .auth/user 登录态"
grep -q '/usr/local/bin/qorch-engines' "$W" && ck || ng "ensure_cli 没接 live 的 qorch-engines"
grep -q 'qoderclicn present' "$W" && ck || ng "ensure_cli 缺少在位快速路径"
if grep -q 'API Key\|QIANWEN_API_KEY\|platform.qianwenai.com' "$W"; then
  ng "向导里还残留 API Key 逻辑"
else
  ck
fi

# 正常扫码：登录态落盘后成功
reset_case
QR_RC=0 MAKE_AUTH=1
stage_login > "$T/ok.out" 2>&1
rc=$?
[ "$rc" -eq 0 ] && ck || ng "正常扫码路径应返回 0，实际 $rc"
[ "$(tr '\n' ' ' < "$T/order")" = "qr ensure " ] && ck || ng "正常路径顺序不对: $(tr '\n' ' ' < "$T/order")"
grep -q 'signed in with qoderclicn' "$T/ok.out" && ck || ng "缺少成功回执"
case "$(cat "$QORCH_RUN_DIR/wizard.log" 2>/dev/null)$(cat "$T/ok.out")" in
  *machine_token*|*sk-*) ng "日志/输出泄露凭据字样" ;;
  *) ck ;;
esac

# 扫码未完成 rc=1：明确报错，不继续 ensure_cli
reset_case
QR_RC=1
( stage_login > "$T/qr1.out" 2>&1 )
rc=$?
[ "$rc" -ne 0 ] && ck || ng "qorch-login rc=1 时应当停下"
grep -q '扫码未完成' "$T/qr1.out" && ck || ng "rc=1 时没有明确报错"
[ "$(tr '\n' ' ' < "$T/order")" = "qr " ] && ck || ng "rc=1 后不该继续 ensure_cli (order=$(tr '\n' ' ' < "$T/order"))"

# 引擎拉不到 rc=5：明确报错
reset_case
QR_RC=5
( stage_login > "$T/qr5.out" 2>&1 )
rc=$?
[ "$rc" -ne 0 ] && ck || ng "qorch-login rc=5 时应当停下"
grep -q '拉不到 qoderclicn' "$T/qr5.out" && ck || ng "rc=5 时没有明确报错"
[ "$(tr '\n' ' ' < "$T/order")" = "qr " ] && ck || ng "rc=5 后不该继续 ensure_cli"

# 扫码返回 0 但没生成 .auth/user：不能假装成功
reset_case
QR_RC=0 MAKE_AUTH=0
( stage_login > "$T/noauth.out" 2>&1 )
rc=$?
[ "$rc" -ne 0 ] && ck || ng "缺 .auth/user 时应当停下"
grep -q '未登录' "$T/noauth.out" && ck || ng "缺登录态时没有明确报错"
[ "$(tr '\n' ' ' < "$T/order")" = "qr ensure " ] && ck || ng "缺登录态路径顺序不对"

# ensure_cli 失败：明确报错
reset_case
QR_RC=0 MAKE_AUTH=1 ENSURE_RC=1
( stage_login > "$T/noensure.out" 2>&1 )
rc=$?
[ "$rc" -ne 0 ] && ck || ng "ensure_cli 失败时应当停下"
grep -q '拉不到 qoderclicn' "$T/noensure.out" && ck || ng "ensure_cli 失败没有明确报错"

printf 'stage_login 单测：%d 通过，%d 失败\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
