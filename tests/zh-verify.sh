#!/usr/bin/env bash
# zh-verify.sh -- qorch 中文渲染前置条件的只读断言（不写任何配置）。
#
# 用法：
#   ./tests/zh-verify.sh                 # 在当前系统（目标系统内）检查
#   ./tests/zh-verify.sh /mnt/target     # 对挂载的目标根检查
#   ./tests/zh-verify.sh --self-test     # 在临时根上自测 PASS/FAIL 判据（CI/开发机可判定）
#
# 依据：UI 在 main.c 硬编码 FONT_CN（Quanya 版改用 Noto Sans CJK SC）；lvgl 用 freetype 渲染中文。
# 目标系统 locale 固定 zh_CN.UTF-8（桌面中文与输入法依赖它）；live 根和日志仍保持英文。
set -u

SELF_TMP=""
self_test() {
  local tmp rc out p=0 f=0
  tmp=$(mktemp -d /tmp/qorch-zh-verify.XXXXXX) || exit 1
  SELF_TMP=$tmp
  trap 'rm -rf "$SELF_TMP"' EXIT
  mkfixture() {
    local root=$1
    rm -rf "$root"
    mkdir -p "$root/usr/share/fonts/noto-cjk" "$root/usr/share/fonts/inter"              "$root/usr/local/bin" "$root/usr/lib"              "$root/etc/systemd/system/multi-user.target.wants"
    : > "$root/usr/share/fonts/noto-cjk/NotoSansCJK-Regular.ttc"
    : > "$root/usr/share/fonts/inter/Inter.ttc"
    : > "$root/usr/local/bin/qorch-ui"
    chmod +x "$root/usr/local/bin/qorch-ui"
    : > "$root/usr/lib/libfreetype.so.6.20.0"
    printf 'LANG=zh_CN.UTF-8\n' > "$root/etc/locale.conf"
    : > "$root/etc/systemd/system/multi-user.target.wants/qorch-ui.service"
  }
  expect() {
    local label=$1 want=$2 root=$3
    out=$("$0" "$root" 2>&1); rc=$?
    if { [ "$want" = PASS ] && [ "$rc" -eq 0 ]; } ||        { [ "$want" = FAIL ] && [ "$rc" -ne 0 ]; }; then
      printf '  %-34s PASS\n' "$label"; p=$((p+1))
    else
      printf '  %-34s FAIL (want %s, rc=%s)\n' "$label" "$want" "$rc"; f=$((f+1))
    fi
  }

  echo "zh-verify 自测（临时根）"
  mkfixture "$tmp/ok"; expect "完整临时根 → PASS" PASS "$tmp/ok"
  mkfixture "$tmp/nointer"; rm -f "$tmp/nointer/usr/share/fonts/inter/Inter.ttc"
  expect "缺可选 Inter 字体仍 PASS" PASS "$tmp/nointer"
  mkfixture "$tmp/nofont"; rm -f "$tmp/nofont/usr/share/fonts/noto-cjk/NotoSansCJK-Regular.ttc"
  expect "缺 Noto CJK 字体 → FAIL" FAIL "$tmp/nofont"
  mkfixture "$tmp/noui"; chmod -x "$tmp/noui/usr/local/bin/qorch-ui"
  expect "qorch-ui 不可执行 → FAIL" FAIL "$tmp/noui"
  mkfixture "$tmp/nolib"; rm -f "$tmp/nolib/usr/lib/libfreetype.so.6.20.0"
  expect "缺 libfreetype → FAIL" FAIL "$tmp/nolib"
  mkfixture "$tmp/badlocale"; printf 'LANG=C.UTF-8\n' > "$tmp/badlocale/etc/locale.conf"
  expect "locale 不是中文 → FAIL" FAIL "$tmp/badlocale"
  mkfixture "$tmp/nounit"; rm -f "$tmp/nounit/etc/systemd/system/multi-user.target.wants/qorch-ui.service"
  expect "缺 qorch-ui 单元 → FAIL" FAIL "$tmp/nounit"

  echo "zh-verify 自测：$p 通过，$f 失败"
  [ "$f" -eq 0 ]
}

if [ "${1:-}" = "--self-test" ]; then
  self_test
  exit $?
fi

ROOT="${1:-/}"
FONT="$ROOT/usr/share/fonts/noto-cjk/NotoSansCJK-Regular.ttc"
FONT_NUM="$ROOT/usr/share/fonts/inter/Inter.ttc"
UI="$ROOT/usr/local/bin/qorch-ui"
UNIT="$ROOT/etc/systemd/system/multi-user.target.wants/qorch-ui.service"
LOCALE="$ROOT/etc/locale.conf"

fail=0
say() { printf '  %-34s %s\n' "$1" "${2:-}"; }
ok()   { say "$1" "PASS"; }
bad()  { say "$1" "FAIL"; fail=1; }

[ -f "$FONT" ] && ok "Noto Sans CJK 字体存在" || bad "Noto Sans CJK 字体缺失: $FONT"
[ -f "$FONT_NUM" ] && ok "Inter 字体存在" || say "Inter 字体缺失（数字回退到中文字体）"
[ -x "$UI" ]   && ok "qorch-ui 可执行" || bad "qorch-ui 不可执行: $UI"

# freetype 运行时：从目标根的库目录找，不依赖宿主 ldconfig。
if find "$ROOT/usr/lib" "$ROOT/lib" -name 'libfreetype.so.6*' -print -quit 2>/dev/null | grep -q .; then
  ok "libfreetype.so.6 存在"
else
  bad "libfreetype.so.6 缺失（UI 起不来）"
fi

# 目标系统语言固定简体中文：stage_bundle 写 /etc/locale.conf=LANG=zh_CN.UTF-8。
if [ -f "$LOCALE" ] && grep -qE '^LANG=zh_CN\.UTF-8$' "$LOCALE"; then
  ok "系统 locale 为 zh_CN.UTF-8"
else
  bad "系统 locale 应为 LANG=zh_CN.UTF-8: $LOCALE"
fi

# UI 单元：目标系统开机要在 tty9 常驻。
[ -e "$UNIT" ] && ok "qorch-ui.service 已启用" || bad "qorch-ui.service 未启用"

if [ "$fail" -eq 0 ]; then
  echo "zh-verify: PASS（中文渲染前置条件齐备）"
else
  echo "zh-verify: FAIL（见上）" >&2
fi
exit "$fail"
