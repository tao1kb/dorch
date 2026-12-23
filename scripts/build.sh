#!/usr/bin/env bash
# 构建 dorch ISO。需要 root（mkarchiso 要求）。
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WORK="${WORK:-/var/tmp/dorch-work}"
OUTDIR="${OUTDIR:-$ROOT/iso}"
PROFILE="$ROOT/profile"

[ "$(id -u)" -eq 0 ] || { echo "需要 root：sudo $0" >&2; exit 1; }
command -v mkarchiso >/dev/null || { echo "缺少 archiso：pacman -S archiso" >&2; exit 1; }

echo "== 1/5 同步 provider 到 airootfs =="
install -d "$PROFILE/airootfs/usr/local/lib/dorch"
install -m 755 "$ROOT"/provider/probe.sh "$PROFILE/airootfs/usr/local/lib/dorch/"
install -m 755 "$ROOT"/provider/plan.sh  "$PROFILE/airootfs/usr/local/lib/dorch/"
install -m 755 "$ROOT"/provider/validate.py "$PROFILE/airootfs/usr/local/lib/dorch/"
install -m 644 "$ROOT"/provider/gfx.py "$PROFILE/airootfs/usr/local/lib/dorch/"

echo "== 2/5 装入 doubao 运行时（整树，含 manifest/resources/task-mode-resource）=="
RT="$ROOT/runtime"
APPDST="$PROFILE/airootfs/usr/local/lib/dorch/app"
if [ -x "$RT/app/doubao" ]; then
  rm -rf "$APPDST"
  install -d "$APPDST"
  cp -a "$RT/app/." "$APPDST/"
  chmod 755 "$APPDST/doubao"
  install -d "$PROFILE/airootfs/usr/local/bin"
  # 符号链接而非 wrapper：实测 live 里 wrapper 的 exec 会 ENOENT，软链接稳定
  ln -sfn /usr/local/lib/dorch/app/doubao "$PROFILE/airootfs/usr/local/bin/doubao"
  echo "   运行时 $(du -sh "$APPDST" | cut -f1) 已装入（入口是符号链接）"
  "$APPDST/doubao" --version 2>&1 | head -1 | sed 's/^/   版本：/'
  for must in manifest.json resources task-mode-resource; do
    [ -e "$APPDST/$must" ] || { echo "!! 运行时缺 $must：-p 会报资源缺失" >&2; exit 1; }
  done
else
  echo "!! runtime/app/doubao 不存在，先跑 scripts/bundle-dorch.sh" >&2
  echo "   （能出镜像，但向导会在登录阶段失败）" >&2
fi

echo "== 3/5 清理旧工作区 =="
rm -rf "$WORK"
mkdir -p "$WORK" "$OUTDIR"

echo "== 4/5 mkarchiso =="
mkarchiso -v -w "$WORK" -o "$OUTDIR" "$PROFILE"

echo "== 5/5 产物 =="
ls -lh "$OUTDIR"/*.iso
sha256sum "$OUTDIR"/*.iso
echo
echo "写入 U 盘：sudo dd if=<iso> of=/dev/sdX bs=4M status=progress oflag=sync"
