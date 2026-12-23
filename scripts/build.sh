#!/usr/bin/env bash
# 构建 qorch ISO。需要 root（mkarchiso 要求）。
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WORK="${WORK:-/var/tmp/qorch-work}"
OUTDIR="${OUTDIR:-$ROOT/iso}"
PROFILE="$ROOT/profile"

[ "$(id -u)" -eq 0 ] || { echo "需要 root：sudo $0" >&2; exit 1; }
command -v mkarchiso >/dev/null || { echo "缺少 archiso：pacman -S archiso" >&2; exit 1; }

echo "== 1/5 同步 provider 到 airootfs =="
install -d "$PROFILE/airootfs/usr/local/lib/qorch"
install -m 755 "$ROOT"/provider/probe.sh "$PROFILE/airootfs/usr/local/lib/qorch/"
install -m 755 "$ROOT"/provider/plan.sh  "$PROFILE/airootfs/usr/local/lib/qorch/"
install -m 755 "$ROOT"/provider/validate.py "$PROFILE/airootfs/usr/local/lib/qorch/"
install -m 644 "$ROOT"/provider/gfx.py "$PROFILE/airootfs/usr/local/lib/qorch/"

echo "== 2/5 引擎不内置（qianwen 在登录阶段现场拉，约 7 MiB 下载）=="
# qorch 的取舍：U 盘里只放拉取器和出码器，不放任何 CLI 运行时。
# 好处是不用每版重打镜像、也不会把 338MB 的旧树带进目标机；
# 代价是首次登录要联网（prepare-live 已经保证 nodejs/npm 在位）。
install -m 755 "$ROOT"/payload/ventoy/pull-engines.sh "$PROFILE/airootfs/usr/local/bin/qorch-engines"
install -m 644 "$ROOT"/payload/ventoy/qrgen.js "$PROFILE/airootfs/usr/local/bin/qrgen.js"
echo "   拉取器：/usr/local/bin/qorch-engines；出码器：/usr/local/bin/qrgen.js"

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
