#!/usr/bin/env bash
# 把本机的 doubao 运行时塞进镜像 profile。
#
# 实测教训（2026-12-18 真机 E2E）：
#   1. doubao 不是只依赖 glibc —— RPATH=$ORIGIN 会加载 9 个私有 .so（约 46MB），
#      还要 gnutls / leancrypto / libgcrypt 这些系统库。少一个就是
#      `error while loading shared libraries: libaha_v8_libm.so`。
#   2. 只拷二进制 + *.so **不够**：`doubao -p` 会报
#      「安装资源缺失、损坏或版本不兼容」，因为 manifest.json / resources/ /
#      task-mode-resource/（约 193MB）没带上。
#   所以这里整树复制（含 manifest、resources、sbox、task-mode-resource、
#   browser-use、update 等），落到 runtime/app/，运行时由 build.sh 原样装进
#   /usr/local/lib/dorch/app/，$ORIGIN 才能解析。
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SRC_DIR="${1:-$HOME/.local/share/doubao_cli/app/current}"
APPDIR="$ROOT/runtime/app"

[ -x "$SRC_DIR/doubao" ] || { echo "找不到可执行的 doubao：$SRC_DIR/doubao" >&2; exit 1; }
[ -f "$SRC_DIR/manifest.json" ] || { echo "缺少 $SRC_DIR/manifest.json，不是完整安装包" >&2; exit 1; }
[ -d "$SRC_DIR/resources" ] || { echo "缺少 $SRC_DIR/resources/，不是完整安装包" >&2; exit 1; }

rm -rf "$APPDIR"
mkdir -p "$APPDIR"
# -a 保留符号链接与权限；末尾 /. 复制目录内容而非目录本身
cp -a "$SRC_DIR/." "$APPDIR/"
chmod 755 "$APPDIR/doubao"
rm -f "$ROOT/runtime/doubao-wrapper"

echo "已打入：$APPDIR（整树）"
du -sh "$APPDIR" | awk '{print "  合计体积：" $1}'
for must in doubao manifest.json resources task-mode-resource; do
  if [ -e "$APPDIR/$must" ]; then echo "  有 $must"; else echo "  !! 缺 $must" >&2; fi
done
echo "--- 需要镜像包清单里存在的系统库 ---"
ldd "$APPDIR/doubao" 2>/dev/null | awk '{print $1}' | sort -u \
  | grep -E "^(libgnutls|libgcrypt|libgmp|libnettle|libhogweed|libidn2|libunistring|libtasn1|libp11-kit|libgpg-error|libleancrypto|libffi|libarchive)" || true
echo "--- 容器里缺的私有库（应全在 app/ 内，ldd 显示 not found 但运行时 \$ORIGIN 能找到）---"
ldd "$APPDIR/doubao" 2>/dev/null | grep "not found" || echo "  无"
