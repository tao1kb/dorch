#!/usr/bin/env bash
# 造一张"Ventoy 式"引导盘（整盘 FAT32，卷标 Ventoy，blkid 会规范成 VENTOY）：
#   盘根 = ISO + QORCH payload；EFI/BOOT/BOOTX64.EFI 是 grub standalone，内嵌菜单。
# 真机形态用 Ventoy 自己的引导器；这里只为在 qemu 里复现同一套引导参数。
# 一次写全，运行期间不要再往这张盘里写东西（会写坏 FAT）。
set -euo pipefail
ROOT=${ROOT:-/home/arch/qorch}
DIR=${DIR:-/home/arch/qorch-work/vm}
IMG=${IMG:-$DIR/qorch-ventoy.img}
ISO_DIR=${ISO_DIR:-/home/arch/qorch-work/iso}
ISO=${ISO:-$(ls -1 "$ISO_DIR"/archlinux-*-x86_64.iso 2>/dev/null | tail -1)}
[ -f "$ISO" ] || { echo "找不到 ISO（$ISO_DIR）" >&2; exit 1; }
CFG=${CFG:-$DIR/grub-qorch.cfg}
SIZE=${SIZE:-1700M}

bash "$ROOT/scripts/make-ventoy-payload.sh" --iso "$ISO" >/dev/null
grub-mkstandalone -O x86_64-efi -o "$DIR/BOOTX64.EFI" \
  --modules="normal linux loopback fat part_gpt part_msdos search search_label probe minicmd sleep all_video gfxterm efi_gop" \
  "boot/grub/grub.cfg=$CFG" >/dev/null

rm -f "$IMG"
qemu-img create -f raw "$IMG" "$SIZE" >/dev/null
mformat -F -i "$IMG" -v Ventoy ::
mmd -i "$IMG" ::/QORCH ::/EFI ::/EFI/BOOT ::/ventoy
mcopy -s -o -i "$IMG" "$ROOT"/payload/ventoy/QORCH/* ::/QORCH/
# LVGL 中文字体：仓库不带（19MB），从 qorch-work/fonts 注入；live 不装字体包
mmd -i "$IMG" ::/QORCH/fonts
FONT_DIR=${FONT_DIR:-/home/arch/qorch-work/fonts}
if [ -f "$FONT_DIR/wqy-microhei.ttc" ]; then
  mcopy -o -i "$IMG" "$FONT_DIR/wqy-microhei.ttc" ::/QORCH/fonts/
else
  echo "!! 缺 $FONT_DIR/wqy-microhei.ttc：LVGL 中文会空白" >&2
fi
mcopy -o  -i "$IMG" "$DIR"/BOOTX64.EFI ::/EFI/BOOT/
mcopy -o  -i "$IMG" "$CFG" ::/ventoy/ventoy_grub.cfg
mcopy -o  -i "$IMG" "$ISO" ::/
echo "disk ready: $IMG"
mdir -i "$IMG" ::/
