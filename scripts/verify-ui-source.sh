#!/bin/bash
# 核对"跟车的 dorch-ui 二进制"与"ui/main.c 源码"是不是同一个东西。
#
# 不比对 md5（编译器版本不同就对不上，见 docs/BUILD-UI.md），改比对**行为契约**：
# 界面要读写哪些 /run/dorch 下的状态文件，二进制里的字符串集合和源码里的字面量
# 必须一一对上。源码里既有完整的 "/run/dorch/xxx"，也有 UIDIR + "/ui-xxx" 拼出来的，
# 所以两边都按"文件名"比。
#
#   scripts/verify-ui-source.sh            # 在仓库根目录跑，比跟车二进制
#   scripts/verify-ui-source.sh --strict   # 另外要求契约文件数 ≥12（防止源码被删残还"通过"）
#   UI_BIN=/tmp/x scripts/verify-ui-source.sh   # 改成比对任意一个二进制（CI 用来比刚编出来的）
set -u

REPO=$(cd "$(dirname "$0")/.." && pwd)
SRC=$REPO/ui/main.c
BIN=${UI_BIN:-$REPO/payload/ventoy/dorch-ui}
STRICT=0
[ "${1:-}" = "--strict" ] && STRICT=1

die() { printf 'verify-ui-source: %s\n' "$*" >&2; exit 1; }
[ -f "$SRC" ] || die "源码不在：ui/main.c（这条评审意见就是这么来的，别把源码再弄丢）"
[ -f "$BIN" ] || die "二进制不在：payload/ventoy/dorch-ui"

T=$(mktemp -d); trap 'rm -rf "$T"' EXIT

# 源码侧：完整路径 + UIDIR 拼接用的 "/ui-xxx" 字面量，取文件名
{
    grep -oE '/run/dorch/[A-Za-z0-9._-]+' "$SRC" | sed 's#.*/##'
    grep -oE '"/[A-Za-z0-9][A-Za-z0-9._-]*"' "$SRC" | tr -d '"' | sed 's#.*/##'
} | grep -vx 'dorch' | sort -u > "$T/src.txt"

# 二进制侧：strings 里的 /run/dorch/xxx，取文件名
strings -n 8 "$BIN" | grep -oE '/run/dorch/[A-Za-z0-9._/-]+' | sed 's#.*/##' \
    | grep -vx 'dorch' | sort -u > "$T/bin.txt"

ns=$(wc -l < "$T/src.txt"); nb=$(wc -l < "$T/bin.txt")
printf '契约文件：源码 %s 个，二进制 %s 个\n' "$ns" "$nb"

rc=0
miss=$(comm -23 "$T/src.txt" "$T/bin.txt")
extra=$(comm -13 "$T/src.txt" "$T/bin.txt")
[ -n "$miss" ] && { printf '源码在用、二进制里没有：\n%s\n' "$miss"; rc=1; }
[ -n "$extra" ] && { printf '二进制里有、源码里没有：\n%s\n' "$extra"; rc=1; }
if [ "$STRICT" = 1 ] && [ "$ns" -lt 12 ]; then
    printf '契约只有 %s 个（应 ≥12）——源码可能被删残了\n' "$ns"; rc=1
fi

printf 'main.c %s 字节；二进制 %s 字节，md5 %s\n' \
    "$(wc -c < "$SRC")" "$(wc -c < "$BIN")" "$(md5sum "$BIN" | cut -d' ' -f1)"
[ "$rc" = 0 ] && printf '一致：二进制内嵌的 /run/dorch 契约与 ui/main.c 完全相同\n'
exit $rc
