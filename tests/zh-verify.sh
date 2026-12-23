#!/usr/bin/env bash
# zh-verify.sh -- qorch 中文渲染前置条件的只读断言（不写任何配置）。
#
# 用法：
#   ./tests/zh-verify.sh                 # 在当前系统（目标系统内）检查
#   ./tests/zh-verify.sh /mnt/target     # 对挂载的目标根检查
#
# 依据：UI 在 main.c 硬编码 FONT_CN（Quanya 版改用 Noto Sans CJK SC）；lvgl 用 freetype 渲染中文，
# 控制台保持英文（C.UTF-8），中文不依赖系统 locale。
set -u
ROOT="${1:-/}"
FONT="$ROOT/usr/share/fonts/noto-cjk/NotoSansCJK-Regular.ttc"
FONT_NUM="$ROOT/usr/share/fonts/inter/Inter.ttc"
UI="$ROOT/usr/local/bin/qorch-ui"
UNIT="$ROOT/etc/systemd/system/multi-user.target.wants/qorch-ui.service"
LOCALE="$ROOT/etc/locale.conf"

fail=0
say() { printf '  %-34s %s\n' "$1" "$2"; }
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

# 双语契约：系统 locale 不得设为中文；中文由 lvgl 自带字体负责。
if [ -f "$LOCALE" ] && grep -qiE '^LANG=zh_' "$LOCALE"; then
  bad "系统 LANG=zh_*（TTY 会满屏 ?）；应为英文"
else
  ok "系统 locale 非中文（TTY 英文契约）"
fi

# UI 单元：目标系统开机要在 tty9 常驻。
[ -e "$UNIT" ] && ok "qorch-ui.service 已启用" || bad "qorch-ui.service 未启用"

if [ "$fail" -eq 0 ]; then
  echo "zh-verify: PASS（中文渲染前置条件齐备）"
else
  echo "zh-verify: FAIL（见上）" >&2
fi
exit "$fail"
