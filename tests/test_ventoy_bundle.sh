#!/bin/bash
# Ventoy 一键包：make-ventoy-payload.sh --iso … --bundle [--with-iso]
# 产出可直接解压到 Ventoy 数据盘根目录的 tar.gz：QORCH/ + ventoy/ventoy_grub.cfg，可选带官方 ISO。
set -u
R="$(cd "$(dirname "$0")/.." && pwd)"
MK="$R/scripts/make-ventoy-payload.sh"
CFG="$R/payload/ventoy/ventoy_grub.cfg"
DIST="$R/dist"
pass=0; fail=0
ck() { pass=$((pass+1)); }
ng() { fail=$((fail+1)); echo "失败: $*"; }

T=$(mktemp -d /tmp/qorch-pack.XXXXXX)
had=0
[ -f "$CFG" ] && { had=1; cp "$CFG" "$T/prev.cfg"; }
cleanup() {
  if [ "$had" = 1 ]; then cp "$T/prev.cfg" "$CFG" 2>/dev/null || true
  else rm -f "$CFG"; fi
  rm -f "$DIST"/qorch-ventoy-2099.*.tar.gz
  rmdir "$DIST" 2>/dev/null || true
  rm -rf "$T"
}
trap cleanup EXIT

echo "Ventoy 一键包"

ISO1="$T/archlinux-2099.03.01-x86_64.iso"
echo "iso-1" > "$ISO1"
OUT1="$DIST/qorch-ventoy-2099.03.01.tar.gz"

bash "$MK" --iso "$ISO1" --bundle >/dev/null 2>&1 && ck || ng "--iso + --bundle 执行失败"
[ -f "$OUT1" ] && ck || ng "未生成 $OUT1"

if [ -f "$OUT1" ]; then
  L="$(tar -tzf "$OUT1")"
  for f in QORCH/boot.sh QORCH/qorch-wizard QORCH/qorch-ui QORCH/provider/plan.sh \
           QORCH/provider/validate.py QORCH/qorch-firstboot.service ventoy/ventoy_grub.cfg; do
    printf '%s\n' "$L" | grep -qx "$f" && ck || ng "包里缺 $f"
  done
  printf '%s\n' "$L" | grep -q '\.iso$' && ng "未加 --with-iso 却把 ISO 打进了包" || ck
  tar -tvzf "$OUT1" | grep -E '^-rwxr-xr-x .* QORCH/boot\.sh$' >/dev/null && ck || ng "包内 QORCH/boot.sh 丢了可执行位"
  tar -xzf "$OUT1" -O ventoy/ventoy_grub.cfg 2>/dev/null | grep -q '^    set iso_path="/archlinux-2099.03.01-x86_64.iso"$' \
    && ck || ng "包内 ventoy_grub.cfg 未指向实际 ISO"
  mkdir -p "$T/unpack" && tar -xzf "$OUT1" -C "$T/unpack" \
    && [ -x "$T/unpack/QORCH/boot.sh" ] && [ -f "$T/unpack/ventoy/ventoy_grub.cfg" ] \
    && ck || ng "解包后的目录结构不对"
fi

ISO2="$T/archlinux-2099.04.01-x86_64.iso"
echo "iso-2" > "$ISO2"
OUT2="$DIST/qorch-ventoy-2099.04.01-with-iso.tar.gz"

bash "$MK" --iso "$ISO2" --bundle --with-iso >/dev/null 2>&1 && ck || ng "--bundle --with-iso 执行失败"
[ -f "$OUT2" ] && ck || ng "未生成 $OUT2"
if [ -f "$OUT2" ]; then
  tar -tzf "$OUT2" | grep -qx 'archlinux-2099.04.01-x86_64.iso' && ck || ng "--with-iso 包里缺 ISO"
  [ "$(tar -xzf "$OUT2" -O archlinux-2099.04.01-x86_64.iso 2>/dev/null)" = "iso-2" ] && ck || ng "包内 ISO 内容不对"
fi

bash "$MK" --bundle >/dev/null 2>&1 && ng "--bundle 未指定 --iso 应当失败" || ck
bash "$MK" --iso "$ISO1" --with-iso >/dev/null 2>&1 && ng "--with-iso 未加 --bundle 应当失败" || ck

printf 'Ventoy 一键包单测：%d 通过，%d 失败\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
