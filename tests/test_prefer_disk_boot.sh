#!/bin/bash
# prefer_disk_boot 的单测：把"忘拔 U 盘"那条路里**最难在真机复现**的分支钉住。
#
# 背景（评审 2026-12-23）：真实装机验过的是"固件里已有目标盘 EFI 条目"那条分支；
# `efibootmgr -c` 新建条目那条 README 自己标着未覆盖——而全新整机恰恰总走这条。
# 这里用假 efibootmgr + 假 findmnt，在没有 UEFI 硬件的机器上把三条分支跑一遍：
#   1) 没有目标盘条目 → 建一条（-p 1 ESP、-L dorch、指向 systemd-boot）→ BootNext/BootOrder 指过去
#   2) 已有条目     → 不建，只把 BootOrder 提到最前 + BootNext
#   3) GRUB 布局    → 建条目时 -l 用 grubx64.efi（不是 systemd-boot）
#   4) 建条目失败   → 不许假装成功：不写 BootNext，屏幕给 warn
set -u
R="$(cd "$(dirname "$0")/.." && pwd)"
W="$R/profile/airootfs/usr/local/bin/dorch-wizard"
[ -f "$W" ] || { echo "找不到 dorch-wizard"; exit 1; }

pass=0; fail=0
# 注意：下面 source 的向导会定义 ok/warn/bad，所以计数器不能用这几个名字。
ck() { pass=$((pass+1)); }
ng() { fail=$((fail+1)); echo "失败: $*"; }

T=$(mktemp -d /tmp/dorch-efi-test.XXXXXX)
trap 'rm -rf "$T"' EXIT
mkdir -p "$T/bin" "$T/home"

# ---- 假 efibootmgr ---------------------------------------------------------
cat > "$T/bin/efibootmgr" <<'FAKE'
#!/bin/sh
state=$EFI_STATE; calls=$EFI_CALLS
[ -f "$state" ] || : > "$state"
case "${1:-}" in
  -c)
    [ "${FAIL_CREATE:-0}" = 1 ] && exit 1
    d=; p=; label=; l=
    shift
    while [ $# -gt 0 ]; do
      case "$1" in
        -d) d=$2; shift 2 ;;
        -p) p=$2; shift 2 ;;
        -L) label=$2; shift 2 ;;
        -l) l=$2; shift 2 ;;
        *) shift ;;
      esac
    done
    last=$(grep -oE '^Boot[0-9A-Fa-f]{4}' "$state" | sed 's/^Boot//' | sort | tail -1)
    [ -n "$last" ] || last=0000
    num=$(printf '%04X' $((0x$last + 1)))
    printf 'Boot%s* %s\tHD(%s)\n' "$num" "$label" "$d" >> "$state"
    echo "create -d $d -p $p -L $label -l $l" >> "$calls"
    ;;
  -o)
    echo "order $2" >> "$calls"
    awk -v o="$2" '/^BootOrder:/{print "BootOrder: " o; next} {print}' "$state" > "$state.new" \
      && mv "$state.new" "$state"
    ;;
  --bootnext)
    echo "bootnext $2" >> "$calls"
    ;;
  *)
    cat "$state"
    ;;
esac
FAKE
chmod 755 "$T/bin/efibootmgr"

cat > "$T/bin/findmnt" <<'FAKE'
#!/bin/sh
# 安装介质没挂在这里：让调用方跳过 umount/eject
exit 1
FAKE
chmod 755 "$T/bin/findmnt"
cat > "$T/bin/eject" <<'FAKE'
#!/bin/sh
echo "eject $*" >> "$EFI_CALLS"
FAKE
chmod 755 "$T/bin/eject"
export PATH="$T/bin:$PATH"

# ---- 加载向导里的函数（不跑主流程）-----------------------------------------
export DORCH_RUN_DIR="$T/run" DORCH_WIZARD_SOURCE_ONLY=1 HOME="$T/home"
# shellcheck disable=SC1090
. "$W" >/dev/null 2>&1

reset_env() {
  : > "$T/calls"
  export EFI_STATE="$T/efi.state" EFI_CALLS="$T/calls"
  printf '%s\n' "$@" > "$EFI_STATE"
  TARGET=/dev/vda
  unset ROOTM
}
calls() { cat "$T/calls" 2>/dev/null || :; }

echo "prefer_disk_boot"

# 1) 全新整机：固件里只有 U 盘和高亮项 → 必须自己建条目
reset_env "BootCurrent: 0001" "BootOrder: 0001,0002" \
          "Boot0001* Ventoy" "Boot0002* UEFI Shell"
prefer_disk_boot >/dev/null 2>&1
c=$(calls)
case "$c" in
  *"create -d /dev/vda -p 1 -L dorch -l \\EFI\\systemd\\systemd-bootx64.efi"*) ck ;;
  *) ng "没按预期建 EFI 条目：$c" ;;
esac
case "$c" in *"bootnext 0003"*) ck ;; *) ng "BootNext 没指向新条目：$c" ;; esac
case "$c" in *"order 0003,0001,0002"*) ck ;; *) ng "BootOrder 没把新条目提到最前：$c" ;; esac

# 2) 已有目标盘条目 → 不再新建，只调整顺序
reset_env "BootCurrent: 0001" "BootOrder: 0001,0003" \
          "Boot0001* Ventoy" "Boot0003* Arch Linux"
prefer_disk_boot >/dev/null 2>&1
c=$(calls)
case "$c" in *create*) ng "已有条目却又建了一条：$c" ;; *) ck ;; esac
case "$c" in *"bootnext 0003"*) ck ;; *) ng "BootNext 没指向已有条目：$c" ;; esac
case "$c" in *"order 0003,0001"*) ck ;; *) ng "BootOrder 没调整：$c" ;; esac

# 3) GRUB 布局（stage_bundle 留了 efi-missing-grub 标记）→ -l 用 grubx64.efi
reset_env "BootCurrent: 0001" "BootOrder: 0001" "Boot0001* Ventoy"
ROOTM="$T/rootm"; mkdir -p "$ROOTM"; : > "$ROOTM/efi-missing-grub"
prefer_disk_boot >/dev/null 2>&1
c=$(calls)
case "$c" in
  *"grubx64.efi"*) ck ;;
  *) ng "GRUB 布局没切到 grubx64.efi：$c" ;;
esac

# 4) 建条目失败 → 不许假装成功（不写 BootNext），且要有可核对的日志行
reset_env "BootCurrent: 0001" "BootOrder: 0001" "Boot0001* Ventoy"
FAIL_CREATE=1 prefer_disk_boot >/dev/null 2>&1
c=$(calls)
case "$c" in *bootnext*) ng "建条目失败却写了 BootNext：$c" ;; *) ck ;; esac
grep -q 'bootnext: none' "$DORCH_RUN_DIR/wizard.log" 2>/dev/null && ck \
  || ng "失败路径没在日志里留 bootnext: none"

printf 'prefer_disk_boot 单测：%d 通过，%d 失败\n' "$pass" "$fail"
[ "$fail" -eq 0 ]