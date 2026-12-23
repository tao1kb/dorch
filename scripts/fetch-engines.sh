#!/bin/bash
# qorch 千问全家桶：把三个引擎抓到 payload 里（Qoder CN / Qwen Code / qianwen CLI）
#
#   用法：scripts/fetch-engines.sh [目标目录]
#   默认目标 payload/ventoy/QORCH/engines；产物 gitignore，不进仓库。
#
# 三条都钉版本、记 sha256/体积到 VERSIONS.json；缓存命中就跳过下载，可反复跑。
# 体积（2026-12-23 实测）：qoder 204 MiB · qwen 313 MiB · qianwen 25 MiB ≈ 542 MiB。
set -euo pipefail

QODER_VER="${QODER_VER:-1.2.3}"
QWEN_VER="${QWEN_VER:-0.31.0}"
QIANWEN_VER="${QIANWEN_VER:-1.15.0}"
MANIFEST="https://static.qoder.com.cn/qoder-cli-cn/channels/manifest.json"
NPM_REGISTRY="${NPM_REGISTRY:-https://registry.npmmirror.com}"

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DEST="${1:-$ROOT/payload/ventoy/QORCH/engines}"
CACHE="$DEST/.cache"
mkdir -p "$CACHE" "$DEST/qoder" "$DEST/qwen-code" "$DEST/qianwen"

log() { printf '[engines] %s\n' "$*"; }

# ---------- 1. Qoder CN：原生二进制 ----------
QODER_TGZ="$CACHE/qoderclicn-linux-x64-$QODER_VER.tar.gz"
QODER_URL=$(curl -fsSL "$MANIFEST" | python3 -c '
import json,sys
m=json.load(sys.stdin)
print([f["url"] for f in m["files"] if f["os"]=="linux" and f["arch"]=="amd64"][0])
')
QODER_SHA=$(curl -fsSL "$MANIFEST" | python3 -c '
import json,sys
m=json.load(sys.stdin)
print([f["sha256"] for f in m["files"] if f["os"]=="linux" and f["arch"]=="amd64"][0])
')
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

# ---------- 2. Qwen Code：npm 树 ----------
if [ ! -f "$DEST/qwen-code/package.json" ] || ! grep -q "\"@qwen-code/qwen-code\": \"$QWEN_VER\"" "$DEST/qwen-code/package.json"; then
  log "npm install qwen-code@$QWEN_VER"
  ( cd "$DEST/qwen-code" && npm i --no-audit --no-fund --registry="$NPM_REGISTRY" \
      "@qwen-code/qwen-code@$QWEN_VER" >/dev/null )
else
  log "cache hit: qwen-code@$QWEN_VER"
fi

# ---------- 3. qianwen CLI：npm 树 ----------
if [ ! -f "$DEST/qianwen/package.json" ] || ! grep -q "\"@qianwenai/qianwen-cli\": \"$QIANWEN_VER\"" "$DEST/qianwen/package.json"; then
  log "npm install qianwen-cli@$QIANWEN_VER"
  ( cd "$DEST/qianwen" && npm i --no-audit --no-fund --registry="$NPM_REGISTRY" \
      "@qianwenai/qianwen-cli@$QIANWEN_VER" >/dev/null )
else
  log "cache hit: qianwen-cli@$QIANWEN_VER"
fi

# ---------- 4. 版本清单 ----------
SIZE_QODER=$(du -sm "$DEST/qoder" | cut -f1)
SIZE_QWEN=$(du -sm "$DEST/qwen-code" | cut -f1)
SIZE_QIANWEN=$(du -sm "$DEST/qianwen" | cut -f1)
cat > "$DEST/VERSIONS.json" <<EOF
{
  "bundle": "qianwen-quanjia-tong",
  "generated_at": "$(date -Is)",
  "engines": {
    "qoder":  {"version": "$QODER_VER", "sha256": "$QODER_SHA", "dir": "qoder",  "size_mib": $SIZE_QODER,  "entry": "qoder/qoderclicn"},
    "qwen":   {"version": "$QWEN_VER",  "sha256": "npm-integrity", "dir": "qwen-code", "size_mib": $SIZE_QWEN, "entry": "qwen-code/node_modules/.bin/qwen"},
    "qianwen":{"version": "$QIANWEN_VER", "sha256": "npm-integrity", "dir": "qianwen", "size_mib": $SIZE_QIANWEN, "entry": "qianwen/node_modules/.bin/qianwen"}
  },
  "total_mib": $((SIZE_QODER + SIZE_QWEN + SIZE_QIANWEN))
}
EOF
log "ok: $DEST/VERSIONS.json (qoder $SIZE_QODER + qwen $SIZE_QWEN + qianwen $SIZE_QIANWEN = $((SIZE_QODER + SIZE_QWEN + SIZE_QIANWEN)) MiB)"
