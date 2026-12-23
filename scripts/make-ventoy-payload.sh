#!/usr/bin/env bash
# 生成 Ventoy 外挂 payload（U 盘根下的 DORCH/），可选直接写进 FAT 镜像。
#
#   ./scripts/make-ventoy-payload.sh                    # 只生成 payload/ventoy/
#   ./scripts/make-ventoy-payload.sh --img /path/x.img  # 再写进 FAT32 镜像（mtools，无需 root）
#
# payload 内容：
#   DORCH/boot.sh         systemd.run 入口
#   DORCH/dorch-wizard   控制台向导
#   DORCH/ui.sh           终端 UI 组件（被向导 source）
#   DORCH/status.sh       底栏遥测
#   DORCH/login.sh        登录（二维码由 CLI 自己出）
#   DORCH/prepare-live.sh 等网络、装 nodejs
#   DORCH/dorch-console.service  tty1 上托管向导
#   DORCH/provider/       probe / plan / validate（模型直出 archinstall 配置）
#   DORCH/app/            完整 doubao 运行时（338M，整树，含 task-mode-resource）
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DST="$ROOT/payload/ventoy/DORCH"
IMG=""

while [ $# -gt 0 ]; do
  case "$1" in
    --img) IMG="$2"; shift 2 ;;
    *) echo "未知参数：$1" >&2; exit 2 ;;
  esac
done

[ -x "$ROOT/runtime/app/doubao" ] || { echo "先跑 scripts/bundle-dorch.sh" >&2; exit 1; }
for must in manifest.json resources task-mode-resource; do
  [ -e "$ROOT/runtime/app/$must" ] || { echo "runtime/app 缺 $must" >&2; exit 1; }
done

echo "== 组装 $DST =="
rm -rf "$DST"/provider "$DST"/schema "$DST"/app "$DST"/tty "$DST"/dorch-wizard
# 旧方案留下的散文件（X+xterm / PIL 二维码 / 自绘终端）。
# 不 rm 的话它们会跟着 payload 一起上传，下次又有人去改它们。
rm -f "$DST"/ask.sh "$DST"/console.sh "$DST"/graphic.sh "$DST"/qrcard.py \
      "$DST"/qrfilter.py "$DST"/qrlogin.sh \
      "$DST"/debug.out "$DST"/boot.log "$DST"/agent.log "$DST"/out.txt
mkdir -p "$DST"/provider "$DST"/app
install -m 755 "$ROOT"/provider/probe.sh "$ROOT"/provider/plan.sh \
               "$ROOT"/provider/validate.py "$DST"/provider/
install -m 644 "$ROOT"/provider/gfx.py "$DST"/provider/
install -m 755 "$ROOT"/profile/airootfs/usr/local/bin/dorch-wizard "$DST"/dorch-wizard
install -m 755 "$ROOT"/payload/ventoy/boot.sh "$DST"/boot.sh
rm -rf "$DST"/tty 2>/dev/null || true
install -m 755 "$ROOT"/payload/ventoy/prepare-live.sh "$DST"/prepare-live.sh
install -m 644 "$ROOT"/payload/ventoy/ui.sh "$DST"/ui.sh
install -m 755 "$ROOT"/payload/ventoy/status.sh "$DST"/status.sh
install -m 755 "$ROOT"/payload/ventoy/login.sh "$DST"/login.sh
install -m 644 "$ROOT"/payload/ventoy/ui-filter.sh "$DST"/ui-filter.sh
install -m 644 "$ROOT"/payload/ventoy/mirror.conf "$DST"/mirror.conf
install -m 644 "$ROOT"/payload/ventoy/dorch-console.service "$DST"/dorch-console.service
install -m 755 "$ROOT"/payload/ventoy/dorch-ui "$DST"/dorch-ui
# UI 看门狗与自检入口：此前只存在于生成目录，重生成会丢，补进源与生成脚本。
install -m 755 "$ROOT"/payload/ventoy/dorch-ui-watch "$DST"/dorch-ui-watch
install -m 644 "$ROOT"/payload/ventoy/dorch-ui-live.service "$DST"/dorch-ui-live.service
install -m 755 "$ROOT"/payload/ventoy/debug.sh "$DST"/debug.sh
install -m 755 "$ROOT"/payload/ventoy/agent.sh "$DST"/agent.sh
# 目标系统首启要用的东西：界面 + 会出码的单元。以前这些是手工往目标盘塞的，
# 换一块新盘就漏一半，表现成开机到 lvgl 永远等二维码。
install -m 755 "$ROOT"/payload/target/firstboot-login "$DST"/firstboot-login
install -m 644 "$ROOT"/payload/target/dorch-firstboot.service "$DST"/dorch-firstboot.service
install -m 644 "$ROOT"/payload/target/dorch-ui.service "$DST"/dorch-ui.service
cp -a "$ROOT"/runtime/app/. "$DST"/app/
chmod 755 "$DST"/app/doubao

echo "   $(du -sh "$DST" | cut -f1)  $(find "$DST" -type f | wc -l) 个文件"

if [ -n "$IMG" ]; then
  command -v mcopy >/dev/null || { echo "缺 mtools（mcopy）" >&2; exit 1; }
  # 同一个镜像不能有两路 mcopy 同时写：FAT 表会被互相踩，两边都卡在 100% CPU
  # 死转、镜像半写坏。2026-12-21 就是这样挂过三个 mcopy、转了近三小时。
  if [ -e "$IMG" ]; then
    others="$(ps -o pid=,args= -C mcopy 2>/dev/null | grep -F -- "$IMG" | grep -v "^ *$$ " || true)"
    if [ -n "$others" ]; then
      echo "另一个 mcopy 正在写这个镜像，不并行写：" >&2
      echo "$others" >&2
      exit 3
    fi
  fi
  echo "== 写入 FAT 镜像 $IMG =="
  mmd -i "$IMG" ::/DORCH ::/DORCH/provider ::/DORCH/app 2>/dev/null || true
  # 之前的版本只拷了 boot.sh 和 dorch-wizard，向导依赖的 ui.sh / status.sh /
  # login.sh / prepare-live.sh / service 全漏了 —— 用 --img 做出来的盘必然起不来。
  mcopy -o -i "$IMG" "$DST"/boot.sh "$DST"/dorch-wizard \
        "$DST"/prepare-live.sh "$DST"/ui.sh "$DST"/status.sh "$DST"/login.sh \
        "$DST"/dorch-console.service "$DST"/dorch-ui \
        "$DST"/firstboot-login "$DST"/dorch-firstboot.service \
        "$DST"/dorch-ui.service "$DST"/dorch-ui-watch \
        "$DST"/dorch-ui-live.service "$DST"/debug.sh "$DST"/agent.sh ::/DORCH/
  mcopy -o -i "$IMG" "$DST"/provider/*.sh "$DST"/provider/*.py ::/DORCH/provider/
  mcopy -o -s -i "$IMG" "$DST"/app/* ::/DORCH/app/
  echo "== 盘内现在 =="
  mdir -i "$IMG" ::/DORCH
fi
