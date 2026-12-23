#!/bin/bash
# 登录收尾契约单测：
#   - .auth/user 出现后不能立刻 kill login；要等 qoderclicn login 自己收尾
#   - 成功判据是 status --output json 的 logged_in=true，不是仅凭文件存在
#   - login 进程直接由 timeout 托管（不套管道子 shell），停止时不会留孤儿
set -u
R="$(cd "$(dirname "$0")/.." && pwd)"
L="$R/payload/ventoy/login.sh"
F="$R/payload/target/firstboot-login"
[ -f "$L" ] && [ -f "$F" ] || { echo "找不到 login 脚本"; exit 1; }

pass=0; fail=0
ck() { pass=$((pass+1)); }
ng() { fail=$((fail+1)); echo "失败: $*"; }

echo "登录收尾与状态校验"

for f in "$L" "$F"; do
  n=$(basename "$f")
  grep -q 'status --output json' "$f" && ck || ng "$n 未用 status 校验登录态"
  grep -q '"logged_in":true' "$f" && ck || ng "$n 未检查 logged_in=true"
  grep -q 'waiting for qoderclicn login to finish' "$f" && ck || ng "$n 没有等 login 收尾"
  grep -q "printf 'y\\\\n' | timeout" "$f" && ng "$n 仍用管道子 shell 起 login" || ck
done
grep -q 'wait "\$LOGIN_PID"' "$L" && ck || ng "login.sh 没 wait LOGIN_PID"
grep -q 'wait "\$LPID"' "$F" && ck || ng "firstboot-login 没 wait LPID"
# 目标机登录配置要落到 arch 家目录并归 arch，别再写 /root 让 arch 用不了
grep -q 'QODER_CFG=/home/arch/.qoder-cn' "$F" && ck || ng "firstboot-login 默认未写 arch 配置目录"
grep -q 'chown -R arch:arch "$QODER_CFG"' "$F" && ck || ng "firstboot-login 扫码后未把配置交给 arch"
grep -q 'chmod -R go-rwx "$QODER_CFG"' "$F" && ck || ng "firstboot-login 未收紧配置权限"

# 功能测试：mock CLI 在写完 .auth/user 后还要做 3 秒收尾。
# 旧逻辑会在文件出现时立刻 kill，login-exit 标记不会出现。
T=$(mktemp -d /tmp/qorch-login-flow.XXXXXX)
trap 'rm -rf "$T"' EXIT
mkdir -p "$T/bin" "$T/eng"
chmod 700 "$T/eng"

cat > "$T/eng/qoderclicn" <<'MOCK'
#!/bin/bash
case "$*" in
  *"--version"*) echo "qoderclicn 1.2.4"; exit 0 ;;
esac
cfg="$2"
shift 2
cmd="${1:-}"
case "$cmd" in
  status)
    echo "status $(date +%s%N)" >> "$EVENT_FILE"
    if [ "${MOCK_LOGGED_IN:-1}" = 1 ]; then
      printf '{\n  "logged_in": true,\n  "version": "1.2.4"\n}\n'
    else
      printf '{\n  "logged_in": false,\n  "version": "1.2.4"\n}\n'
    fi
    exit 0
    ;;
  login)
    echo "login-start $(date +%s%N)" >> "$EVENT_FILE"
    echo "Starting browser login..."
    echo "https://qoder.cn/device/selectAccounts?machine_token=MOCK-SECRET-TOKEN"
    if [ "${MOCK_SLOW:-1}" = 1 ]; then
      sleep 1
      mkdir -p "$cfg/.auth"
      printf 'stub\n' > "$cfg/.auth/user"
      echo "cred-saved $(date +%s%N)" >> "$EVENT_FILE"
      sleep 3
    else
      mkdir -p "$cfg/.auth"
      printf 'stub\n' > "$cfg/.auth/user"
      echo "cred-saved $(date +%s%N)" >> "$EVENT_FILE"
    fi
    echo "login-exit $(date +%s%N)" >> "$EVENT_FILE"
    echo "Login successful!"
    exit 0
    ;;
esac
exit 0
MOCK
chmod 755 "$T/eng/qoderclicn"

cat > "$T/bin/qrencode" <<'MOCK'
#!/bin/bash
out=""
while [ $# -gt 0 ]; do
  case "$1" in
    -o) out="$2"; shift 2 ;;
    *) shift ;;
  esac
done
[ -n "$out" ] || exit 1
printf 'PNG\n' > "$out"
exit 0
MOCK
cat > "$T/bin/pgrep" <<'MOCK'
#!/bin/bash
exit 0
MOCK
cat > "$T/bin/pkill" <<'MOCK'
#!/bin/bash
exit 0
MOCK
cat > "$T/bin/chvt" <<'MOCK'
#!/bin/bash
exit 0
MOCK
chmod 755 "$T/bin/"*

run_login() {
  local tag=$1
  mkdir -p "$T/$tag/run" "$T/$tag/sync" "$T/$tag/cfg" "$T/$tag/runtime" "$T/$tag/home"
  chmod 700 "$T/$tag/cfg" "$T/$tag/runtime"
  : > "$T/$tag/events"
  if [ "$tag" = ok ]; then
    MOCK_LOGGED_IN=1 MOCK_SLOW=1 \
      EVENT_FILE="$T/$tag/events" \
      QORCH_RUN_DIR="$T/$tag/run" QORCH_SYNC_DIR="$T/$tag/sync" QORCH_QR="$T/$tag/qr.png" \
      QENG="$T/eng" QODER_CFG="$T/$tag/cfg" QODER_RUNTIME="$T/$tag/runtime" \
      QODER_HOME="$T/$tag/home" PATH="$T/bin:$PATH" \
      bash "$L" > "$T/$tag/out" 2>&1
  else
    MOCK_LOGGED_IN=0 MOCK_SLOW=0 \
      EVENT_FILE="$T/$tag/events" \
      QORCH_RUN_DIR="$T/$tag/run" QORCH_SYNC_DIR="$T/$tag/sync" QORCH_QR="$T/$tag/qr.png" \
      QENG="$T/eng" QODER_CFG="$T/$tag/cfg" QODER_RUNTIME="$T/$tag/runtime" \
      QODER_HOME="$T/$tag/home" PATH="$T/bin:$PATH" \
      bash "$L" > "$T/$tag/out" 2>&1
  fi
}

run_login ok
rc=$?
[ "$rc" -eq 0 ] && ck || ng "正常路径应 rc=0，实际 $rc"
grep -q '^login-exit ' "$T/ok/events" && ck || ng "login 没自然退出（被提前 kill）"
line_exit=$(grep -n '^login-exit ' "$T/ok/events" | cut -d: -f1 | head -1)
line_status=$(grep -n '^status ' "$T/ok/events" | cut -d: -f1 | head -1)
[ -n "$line_exit" ] && [ -n "$line_status" ] && [ "$line_exit" -lt "$line_status" ] && ck \
  || ng "status 校验不在 login 退出之后（exit=$line_exit status=$line_status）"
grep -q 'waiting for qoderclicn login to finish' "$T/ok/run/qr.log" && ck \
  || ng "日志没有等待 login 收尾"
grep -q 'Signed in. Continuing' "$T/ok/out" && ck || ng "没有成功回执"
[ ! -e "$T/ok/qr.png" ] && ck || ng "成功后二维码未清理"
ls "$T/ok/run"/.qoder-login* >/dev/null 2>&1 && ng "敏感临时文件未清理" || ck
grep -rq 'MOCK-SECRET-TOKEN' "$T/ok/run" "$T/ok/sync" "$T/ok/out" 2>/dev/null \
  && ng "日志/输出泄露了授权 URL" || ck

run_login noauth
rc=$?
[ "$rc" -ne 0 ] && ck || ng "status=false 时不应返回成功"
[ "$(grep -c '^status ' "$T/noauth/events")" -ge 1 ] && ck || ng "未调用 status 校验"
grep -q 'credentials saved but qoderclicn status is not logged in' "$T/noauth/run/qr.log" \
  && ck || ng "没有记录 status 未登录"
grep -q 'not signed in after 3 rounds' "$T/noauth/run/qr.log" && ck || ng "未按失败收尾"

printf '登录收尾单测：%d 通过，%d 失败\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
