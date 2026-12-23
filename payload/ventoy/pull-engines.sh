#!/bin/bash
# qorch · 现场拉取 qianwen CLI（在 live 内运行：root、已联网、node 已装）
#
#   pull-engines.sh [目标目录]      默认 /run/qorch/engines
#
# 只装一个引擎：qianwen CLI（@qianwenai/qianwen-cli）。
# 它覆盖 qorch 的全部 AI 用途——plan.sh 的一次性非交互调用（chat create --request --format json）；
# qorch 不需要 agent 工具循环，所以不装 Qoder / Qwen Code。
#
# 体积：下载约 7 MiB，落盘约 25 MiB（44 个 npm 包），装进 tmpfs，退出即散。
# 进度写 /run/qorch/cli-status.txt（第一行百分比，第二行动作），UI 只读这个文件。
# 失败 fail-closed：写 fail 状态并非零退出，不假装装好了。
set -u

RUN=/run/qorch
DEST="${1:-$RUN/engines}"
STATUS="$RUN/cli-status.txt"
QIANWEN_VER="${QIANWEN_VER:-1.15.0}"

mkdir -p "$RUN" "$DEST" /usr/local/bin

status() { printf '%s\n%s\n' "$1" "$2" >"$STATUS" 2>/dev/null || true; }
die()    { status "fail" "$1"; echo "!! $1" >&2; exit 1; }
log()    { echo "[engines] $*"; }

# 源：mirror.conf 是唯一出处（内核参数 qorch.npm= 可覆盖）
[ -f /run/ventoy/QORCH/mirror.conf ] && . /run/ventoy/QORCH/mirror.conf
[ -f "$(dirname "$0")/mirror.conf" ] && . "$(dirname "$0")/mirror.conf"
NPM="${QORCH_NPM_REGISTRY:-https://registry.npmmirror.com}"

command -v node >/dev/null 2>&1 || die "node 未安装：先由 prepare-live 装 nodejs"
command -v npm  >/dev/null 2>&1 || die "npm 未安装：先由 prepare-live 装 nodejs"

if [ -x "$DEST/qianwen/node_modules/.bin/qianwen" ]; then
  log "qianwen-cli 已在位，跳过"
else
  status "20" "安装 qianwen CLI $QIANWEN_VER（约 7 MiB）"
  npm i --no-audit --no-fund --registry="$NPM" --prefix "$DEST/qianwen" \
      "@qianwenai/qianwen-cli@$QIANWEN_VER" >>"$RUN/engines-npm.log" 2>&1 \
    || die "qianwen-cli 安装失败（见 $RUN/engines-npm.log）"
  [ -x "$DEST/qianwen/node_modules/.bin/qianwen" ] || die "qianwen-cli 装完找不到入口"
fi

# 包装命令：凭据/配置/缓存全隔离在 /run/qorch/engines/qianwen，退出即散
mkdir -p "$DEST/qianwen/.config" "$DEST/qianwen/.cache"
# qianwen 自己建配置目录时用 0755（实测），凭据在里面，所以由我们收紧到 0700
chmod 700 "$DEST/qianwen" "$DEST/qianwen/.config" 2>/dev/null || true
cat >/usr/local/bin/qianwen <<EOF
#!/bin/sh
export HOME=$DEST/qianwen
export XDG_CONFIG_HOME=$DEST/qianwen/.config
export XDG_CACHE_HOME=$DEST/qianwen/.cache
exec $DEST/qianwen/node_modules/.bin/qianwen "\$@"
EOF
chmod 755 /usr/local/bin/qianwen
ln -sfn /usr/local/bin/qianwen /usr/local/bin/qorch-cli

cat >"$DEST/VERSIONS.json" <<EOF
{
  "bundle": "qianwen",
  "mode": "pulled-at-install-time",
  "generated_at": "$(date -Is)",
  "engines": {
    "qianwen": {"version": "$QIANWEN_VER", "entry": "qianwen/node_modules/.bin/qianwen", "size_mib": $(du -sm "$DEST/qianwen" | cut -f1)}
  }
}
EOF
status "100" "qianwen CLI 就绪"
log "ok: qianwen $QIANWEN_VER → $DEST/qianwen"
