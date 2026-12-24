#!/bin/bash
# Ventoy 菜单契约：ISO 文件名与 UUID 不写死，按实际 ISO 生成。
#   - 模板只留 @ISO_NAME@，不含 archisosearchuuid / 具体日期 ISO
#   - make-ventoy-payload.sh --iso 按给定 ISO 生成 ventoy_grub.cfg
#   - 启动参数走 search + probe + img_dev/img_loop（与 ISO 自带 loopback.cfg 同款）
set -u
R="$(cd "$(dirname "$0")/.." && pwd)"
MK="$R/scripts/make-ventoy-payload.sh"
TPL="$R/payload/ventoy/ventoy_grub.cfg.in"
OUT="$R/payload/ventoy/ventoy_grub.cfg"
pass=0; fail=0
ck() { pass=$((pass+1)); }
ng() { fail=$((fail+1)); echo "失败: $*"; }

T=$(mktemp -d /tmp/qorch-grub.XXXXXX)
had=0
[ -f "$OUT" ] && { had=1; cp "$OUT" "$T/prev.cfg"; }
cleanup() {
  if [ "$had" = 1 ]; then cp "$T/prev.cfg" "$OUT" 2>/dev/null || true
  else rm -f "$OUT"; fi
  rm -rf "$T"
}
trap cleanup EXIT

echo "Ventoy 菜单（按实际 ISO 生成）"

[ -f "$TPL" ] && ck || ng "缺模板 $TPL"
grep -q '@ISO_NAME@' "$TPL" && ck || ng "模板缺 @ISO_NAME@ 占位符"
grep -Ev '^[[:space:]]*#' "$TPL" | grep -q 'archisosearchuuid' && ng "模板仍写 archisosearchuuid" || ck
grep -qE 'archlinux-[0-9]{4}\.[0-9]{2}\.[0-9]{2}-x86_64\.iso' "$TPL" \
  && ng "模板仍写死 ISO 文件名" || ck

ISO1="$T/archlinux-2099.01.01-x86_64.iso"
: > "$ISO1"
bash "$MK" --iso "$ISO1" >/dev/null 2>&1 && ck || ng "make-ventoy-payload.sh --iso 执行失败"
[ -f "$OUT" ] && ck || ng "未生成 ventoy_grub.cfg"
grep -q '^    set iso_path="/archlinux-2099.01.01-x86_64.iso"$' "$OUT" && ck || ng "生成的 iso_path 不是实际 ISO"
grep -q '@ISO_NAME@' "$OUT" && ng "生成物残留占位符" || ck
grep -Ev '^[[:space:]]*#' "$OUT" | grep -q 'archisosearchuuid' && ng "生成物仍写 archisosearchuuid" || ck
grep -q 'search --no-floppy --set=root --file "${iso_path}"' "$OUT" && ck || ng "缺 search --file"
grep -q 'probe --set .* --fs-uuid' "$OUT" && ck || ng "缺 probe fs-uuid"
grep -q 'img_dev=UUID=${' "$OUT" && grep -q 'img_loop="${iso_path}"' "$OUT" && ck || ng "缺 img_dev/img_loop"
grep -q 'systemd.run=/run/ventoy/QORCH/boot.sh' "$OUT" && ck || ng "缺 systemd.run 注入"

# 换 ISO 重新生成：旧文件名不能残留
ISO2="$T/archlinux-2099.02.01-x86_64.iso"
: > "$ISO2"
bash "$MK" --iso "$ISO2" >/dev/null 2>&1 || true
grep -q '^    set iso_path="/archlinux-2099.02.01-x86_64.iso"$' "$OUT" && ck || ng "换 ISO 后未更新 iso_path"
grep -q '2099.01.01' "$OUT" && ng "换 ISO 后残留旧文件名" || ck

# 不存在的 ISO 必须拒绝
if bash "$MK" --iso "$T/nope.iso" >/dev/null 2>&1; then
  ng "不存在的 ISO 应当失败"
else ck; fi

# 测试脚本里也不许再写死具体某个月的 ISO
grep -q 'archlinux-2026\.12\.01-x86_64\.iso' "$R/scripts/test/make-boot-disk.sh" "$R/scripts/test/run-qorch-live.sh" \
  && ng "测试脚本仍写死 ISO 默认值" || ck

if command -v grub-script-check >/dev/null 2>&1; then
  grub-script-check "$OUT" >/dev/null 2>&1 && ck || ng "grub-script-check 语法失败"
fi

printf 'Ventoy 菜单契约单测：%d 通过，%d 失败\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
