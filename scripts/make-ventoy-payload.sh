#!/usr/bin/env bash
# 生成 Ventoy 外挂 payload（U 盘根下的 QORCH/），可选按实际 ISO 生成
# ventoy_grub.cfg，以及直接写进 FAT 镜像。
#
#   ./scripts/make-ventoy-payload.sh                               # 只生成 payload/ventoy/QORCH/
#   ./scripts/make-ventoy-payload.sh --iso /path/archlinux-*.iso   # 同时生成 payload/ventoy/ventoy_grub.cfg
#   ./scripts/make-ventoy-payload.sh --iso … --img /path/x.img     # 再写进 FAT32 镜像（mtools，无需 root）
#
# ventoy_grub.cfg 由 payload/ventoy/ventoy_grub.cfg.in 模板按实际 ISO 文件名生成，
# 不进仓库（.gitignore）；换月度 ISO 时用新 ISO 重跑本脚本即可，不再手改文件名或 UUID。
#
# payload 内容：
#   QORCH/boot.sh         systemd.run 入口
#   QORCH/qorch-wizard   控制台向导
#   QORCH/ui.sh           终端 UI 组件（被向导 source）
#   QORCH/status.sh       底栏遥测
#   QORCH/login.sh        登录（qoderclicn device URL 由 qrencode 画成 PNG）
#   QORCH/prepare-live.sh 等网络、装 qrencode/freetype2
#   QORCH/qorch-console.service  tty1 上托管向导
#   QORCH/provider/       probe / plan / validate（模型直出 archinstall 配置）
#   QORCH/qoderclicn-shim 目标机的 qoderclicn 包装/按需下载
#   QORCH/qodercn-web     目标机 Qoder 网页/手机远程控制入口
#   （不装任何内置 CLI 运行时：qoderclicn 由 /usr/local/bin/qorch-engines 在登录阶段现场拉）
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DST="$ROOT/payload/ventoy/QORCH"
TEMPLATE="$ROOT/payload/ventoy/ventoy_grub.cfg.in"
GRUB_CFG="$ROOT/payload/ventoy/ventoy_grub.cfg"
IMG=""
ISO=""

while [ $# -gt 0 ]; do
  case "$1" in
    --img) [ $# -ge 2 ] || { echo "--img 需要一个镜像路径" >&2; exit 2; }; IMG="$2"; shift 2 ;;
    --iso) [ $# -ge 2 ] || { echo "--iso 需要一个 ISO 路径" >&2; exit 2; }; ISO="$2"; shift 2 ;;
    *) echo "未知参数：$1" >&2; exit 2 ;;
  esac
done

if [ -n "$ISO" ]; then
  [ -f "$ISO" ] || { echo "找不到 ISO：$ISO" >&2; exit 1; }
  [ -f "$TEMPLATE" ] || { echo "缺模板：$TEMPLATE" >&2; exit 1; }
  ISO_NAME="$(basename "$ISO")"
  cfg_content="$(cat "$TEMPLATE")"
  cfg_content="${cfg_content//@ISO_NAME@/$ISO_NAME}"
  printf '%s\n' "$cfg_content" > "$GRUB_CFG"
  echo "== 生成 $GRUB_CFG（ISO: $ISO_NAME）=="
else
  echo "提示：未指定 --iso，跳过生成 ventoy_grub.cfg（模板：$TEMPLATE）"
fi

echo "== 组装 $DST =="
rm -rf "$DST"/provider "$DST"/schema "$DST"/app "$DST"/tty "$DST"/qorch-wizard
# 旧方案留下的散文件（X+xterm / PIL 二维码 / 自绘终端）。
# 不 rm 的话它们会跟着 payload 一起上传，下次又有人去改它们。
rm -f "$DST"/ask.sh "$DST"/console.sh "$DST"/graphic.sh "$DST"/qrcard.py \
      "$DST"/qrfilter.py "$DST"/qrlogin.sh \
      "$DST"/qrgen.js "$DST"/qianwen-shim \
      "$DST"/debug.sh "$DST"/agent.sh \
      "$DST"/debug.out "$DST"/boot.log "$DST"/agent.log "$DST"/out.txt
mkdir -p "$DST"/provider
install -m 755 "$ROOT"/provider/probe.sh "$ROOT"/provider/plan.sh \
               "$ROOT"/provider/validate.py "$DST"/provider/
install -m 644 "$ROOT"/provider/gfx.py "$DST"/provider/
install -m 755 "$ROOT"/profile/airootfs/usr/local/bin/qorch-wizard "$DST"/qorch-wizard
install -m 755 "$ROOT"/payload/ventoy/boot.sh "$DST"/boot.sh
rm -rf "$DST"/tty 2>/dev/null || true
install -m 755 "$ROOT"/payload/ventoy/prepare-live.sh "$DST"/prepare-live.sh
install -m 644 "$ROOT"/payload/ventoy/ui.sh "$DST"/ui.sh
install -m 755 "$ROOT"/payload/ventoy/status.sh "$DST"/status.sh
install -m 755 "$ROOT"/payload/ventoy/login.sh "$DST"/login.sh
install -m 644 "$ROOT"/payload/ventoy/ui-filter.sh "$DST"/ui-filter.sh
install -m 644 "$ROOT"/payload/ventoy/mirror.conf "$DST"/mirror.conf
install -m 644 "$ROOT"/payload/ventoy/qorch-console.service "$DST"/qorch-console.service
# 单引擎：拉取器 + 目标机 shim（二维码由 qrencode 直接出 PNG）。少一件 boot.sh 就会半途报错。
install -m 755 "$ROOT"/payload/ventoy/pull-engines.sh "$DST"/pull-engines.sh
install -m 755 "$ROOT"/payload/ventoy/qoderclicn-shim "$DST"/qoderclicn-shim
install -m 755 "$ROOT"/payload/target/qodercn-web "$DST"/qodercn-web
install -m 755 "$ROOT"/payload/ventoy/qorch-ui "$DST"/qorch-ui
# UI 看门狗与自检入口：此前只存在于生成目录，重生成会丢，补进源与生成脚本。
install -m 755 "$ROOT"/payload/ventoy/qorch-ui-watch "$DST"/qorch-ui-watch
install -m 644 "$ROOT"/payload/ventoy/qorch-ui-live.service "$DST"/qorch-ui-live.service
# 目标系统首启要用的东西：界面 + 会出码的单元。以前这些是手工往目标盘塞的，
# 换一块新盘就漏一半，表现成开机到 lvgl 永远等二维码。
install -m 755 "$ROOT"/payload/target/firstboot-login "$DST"/firstboot-login
install -m 644 "$ROOT"/payload/target/qorch-firstboot.service "$DST"/qorch-firstboot.service
install -m 644 "$ROOT"/payload/target/qorch-ui.service "$DST"/qorch-ui.service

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
  mmd -i "$IMG" ::/QORCH ::/QORCH/provider 2>/dev/null || true
  # 之前的版本只拷了 boot.sh 和 qorch-wizard，向导依赖的 ui.sh / status.sh /
  # login.sh / prepare-live.sh / service 全漏了 —— 用 --img 做出来的盘必然起不来。
  mcopy -o -i "$IMG" "$DST"/boot.sh "$DST"/qorch-wizard \
        "$DST"/prepare-live.sh "$DST"/ui.sh "$DST"/status.sh "$DST"/login.sh \
        "$DST"/ui-filter.sh "$DST"/mirror.conf "$DST"/pull-engines.sh \
        "$DST"/qoderclicn-shim "$DST"/qodercn-web \
        "$DST"/qorch-console.service "$DST"/qorch-ui \
        "$DST"/firstboot-login "$DST"/qorch-firstboot.service \
        "$DST"/qorch-ui.service "$DST"/qorch-ui-watch \
        "$DST"/qorch-ui-live.service ::/QORCH/
  mcopy -o -i "$IMG" "$DST"/provider/*.sh "$DST"/provider/*.py ::/QORCH/provider/
  if [ -n "$ISO" ]; then
    mmd -i "$IMG" ::/ventoy 2>/dev/null || true
    mcopy -o -i "$IMG" "$GRUB_CFG" ::/ventoy/ventoy_grub.cfg
    echo "   ::/ventoy/ventoy_grub.cfg 已写入（ISO: $ISO_NAME）"
  else
    echo "   提示：未指定 --iso，未往镜像写 /ventoy/ventoy_grub.cfg"
  fi
  echo "== 盘内现在 =="
  mdir -i "$IMG" ::/QORCH
fi
