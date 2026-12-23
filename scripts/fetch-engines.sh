#!/bin/bash
# qorch · 把 qoderclicn 抓到 payload 里（预下载缓存用，不是 live 主路径）
#
#   用法：scripts/fetch-engines.sh [目标目录]
#   默认目标 payload/ventoy/QORCH/engines；产物 gitignore，不进仓库。
#
# 只抓一个引擎：Qoder CN 原生 CLI（qoderclicn）。
# 版本从官方 manifest 取，记 sha256/体积到 VERSIONS.json；缓存命中就跳过下载。
set -euo pipefail

QODER_VER="${QODER_VER:-1.2.4}"
MANIFEST="https://static.qoder.com.cn/qoder-cli-cn/channels/manifest.json"

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DEST="${1:-$ROOT/payload/ventoy/QORCH/engines}"
CACHE="$DEST/.cache"
mkdir -p "$CACHE" "$DEST/qoder"

log() { printf '[engines] %s\n' "$*"; }

# ---------- Qoder CN：原生二进制 ----------
QODER_TGZ="$CACHE/qoderclicn-linux-x64-$QODER_VER.tar.gz"
MANIFEST_JSON=$(curl -fsSL "$MANIFEST")
MANIFEST_LATEST=$(printf '%s' "$MANIFEST_JSON" | python3 -c '
import json,sys
m=json.load(sys.stdin)
print(m.get("version") or m.get("latest") or "")
')
QODER_URL=$(printf '%s' "$MANIFEST_JSON" | python3 -c '
import json,sys
m=json.load(sys.stdin)
print([f["url"] for f in m["files"] if f["os"]=="linux" and f["arch"]=="amd64"][0])
')
QODER_SHA=$(printf '%s' "$MANIFEST_JSON" | python3 -c '
import json,sys
m=json.load(sys.stdin)
print([f["sha256"] for f in m["files"] if f["os"]=="linux" and f["arch"]=="amd64"][0])
')
if [ -n "$MANIFEST_LATEST" ] && [ "$MANIFEST_LATEST" != "$QODER_VER" ]; then
  log "!! manifest version $MANIFEST_LATEST != pinned $QODER_VER（请核对后同时更新 pull-engines.sh 与 qoderclicn-shim）"
  exit 1
fi
case "$QODER_URL" in
  *"/releases/$QODER_VER/"*) ;;
  *) log "!! manifest url 不是 $QODER_VER：$QODER_URL"; exit 1 ;;
esac
if [ ! -f "$QODER_TGZ" ]; then
  log "download $QODER_URL"
  curl -fsSL --retry 2 -o "$QODER_TGZ" "$QODER_URL"
else
  log "cache hit: $QODER_TGZ"
fi
echo "$QODER_SHA  $QODER_TGZ" | sha256sum -c - >/dev/null || {
  log "!! sha256 mismatch: $QODER_TGZ"; exit 1; }
tar -xzf "$QODER_TGZ" -C "$DEST/qoder" ./qoderclicn
chmod 755 "$DEST/qoder/qoderclicn"
"$DEST/qoder/qoderclicn" --version >/dev/null || { log "!! qoderclicn 无法运行"; exit 1; }

SIZE_QODER=$(du -sm "$DEST/qoder" | cut -f1)
cat > "$DEST/VERSIONS.json" <<EOF
{
  "bundle": "qoder",
  "generated_at": "$(date -Is)",
  "engines": {
    "qoder": {"version": "$QODER_VER", "sha256": "$QODER_SHA", "dir": "qoder", "size_mib": $SIZE_QODER, "entry": "qoder/qoderclicn"}
  },
  "total_mib": $SIZE_QODER
}
EOF
log "ok: $DEST/VERSIONS.json (qoder $SIZE_QODER MiB)"
