#!/bin/bash
# qorch · 现场拉取 qoderclicn（在 live 内运行：root、已联网）
#
#   pull-engines.sh [目标目录]      默认 /run/qorch/engines
#
# 只装一个引擎：Qoder CN 原生 CLI（qoderclicn）。
# 它覆盖 qorch 的全部 AI 用途——plan.sh 的一次性非交互调用
# （qoderclicn -p ... --output-format json），不依赖 node/npm。
#
# 版本钉死并校验 sha256（来源：static.qoder.com.cn 的 channels/manifest.json）；
# 落盘约 205 MiB 在 tmpfs，退出即散。失败 fail-closed，不假装装好了。
# 下载期间每秒把「已下/总量 · 速度 · 剩余时间」写进 cli-status.txt 和日志，
# 界面上不出现只有一条不动进度条的黑盒。
set -u

RUN=${QORCH_RUN_DIR:-/run/qorch}
BINDIR=${QORCH_BINDIR:-/usr/local/bin}
DEST="${1:-$RUN/engines}"
STATUS="$RUN/cli-status.txt"
ENGLOG="$RUN/engines-qoder.log"
QODER_VER="${QODER_VER:-1.2.4}"
QODER_URL="${QODER_URL:-https://static.qoder.com.cn/qoder-cli-cn/releases/$QODER_VER/qoderclicn-linux-x64.tar.gz}"
QODER_SHA="${QODER_SHA:-c5770d1d522213b2995ac7c04772bc92873863aa8383fa018bd8c588807119fa}"
# 已校验的官方安装包优先复用 Ventoy 数据盘上的缓存，省掉重复下载的 ~92 MB。
# 只缓存二进制压缩包（不含任何登录凭据）；每次复用前都重新校验 sha256。
CACHE_DIR="${QORCH_CACHE_DIR:-/run/ventoy/QORCH/cache}"
CACHE_TGZ="$CACHE_DIR/qoderclicn-linux-x64-$QODER_VER.tar.gz"

mkdir -p "$RUN" "$DEST" "$BINDIR"
mkdir -p "$RUN/qoder-cn" "$RUN/qoder-runtime"
chmod 700 "$RUN/qoder-cn" "$RUN/qoder-runtime" 2>/dev/null || true

status() { printf '%s\n%s\n' "$1" "$2" >"$STATUS" 2>/dev/null || true; }
die()    { status "fail" "$1"; echo "!! $1" >&2; exit 1; }
# 日志给 TTY/串口看，按双语契约用英文；带 [HH:MM:SS] 前缀才能过界面的白名单过滤器。
log()    { printf '[%s] engines: %s\n' "$(date +%T)" "$*"; }
mb()     { awk -v b="${1:-0}" 'BEGIN{printf "%.1f", (b+0)/1048576}'; }
rate()   { awk -v b="${1:-0}" 'BEGIN{ if (b+0>=1048576) printf "%.1f MB/s", (b+0)/1048576; else printf "%.0f KB/s", (b+0)/1024 }'; }
eta_txt() {
  local s=${1:-0}
  if [ "$s" -ge 90 ]; then printf '剩约 %d 分' $(( (s + 30) / 60 ))
  else printf '剩约 %d 秒' "$s"; fi
}

# 服务端文件大小：先 HEAD 的 Content-Length；拿不到再试 1 字节 Range 的 Content-Range。
http_total() {
  local t
  t=$(curl -fsIL --retry 2 --connect-timeout 15 --max-time 20 "$1" 2>/dev/null \
      | tr -d '\r' \
      | awk 'BEGIN{IGNORECASE=1} tolower($1)=="content-length:"{gsub(/[^0-9]/,"",$2); n=$2+0} END{printf "%d", n+0}')
  if [ "${t:-0}" -le 0 ]; then
    t=$(curl -fsSL -r 0-0 -D - -o /dev/null --connect-timeout 15 --max-time 20 "$1" 2>/dev/null \
        | tr -d '\r' \
        | awk 'BEGIN{IGNORECASE=1} tolower($1)=="content-range:"{split($2,a,"/"); gsub(/[^0-9]/,"",a[2]); n=a[2]+0} END{printf "%d", n+0}')
  fi
  printf '%s' "${t:-0}"
}

CPID=""
cleanup_dl() { [ -n "${CPID:-}" ] && kill "$CPID" 2>/dev/null || true; }
trap cleanup_dl EXIT INT TERM HUP

# 缓存只在「可写且至少剩 100 MiB」时启用；空间不够就退回 tmpfs，不挤占 U 盘。
# 安装包约 92 MB（解压后 ~205 MiB），100 MiB 给缓存文件留了余量。
CACHE_SPAN=85
cache_usable() {
  [ -n "$CACHE_DIR" ] || return 1
  mkdir -p "$CACHE_DIR" 2>/dev/null || return 1
  [ -w "$CACHE_DIR" ] || return 1
  local avail_kb
  avail_kb=$(df -Pk "$CACHE_DIR" 2>/dev/null | awk 'NR==2{print $4+0}')
  [ "${avail_kb:-0}" -ge 102400 ]
}

# download_file <url> <out> <label> <version> <占进度条上限的百分比>
download_file() {
  local url=$1 out=$2 name=$3 ver=$4 span=${5:-85}
  local total got prev=0 ewma=0 t0 now pct rem speed=0 rc=0 d
  total=$(http_total "$url")
  rm -f "$out"
  : >>"$ENGLOG"
  if [ "${total:-0}" -gt 0 ]; then
    log "download $name $ver: $(basename "$url") · $(mb "$total") MB · source static.qoder.com.cn"
    status 0 "下载 $name $ver · 0.0/$(mb "$total") MB · 准备连接…"
  else
    log "download $name $ver: $(basename "$url") · size unknown · source static.qoder.com.cn"
    status 0 "下载 $name $ver · 0.0 MB · 服务器未给大小，无法估算剩余时间"
  fi
  curl -fL --retry 3 --connect-timeout 15 --max-time 600 \
    -o "$out" "$url" >>"$ENGLOG" 2>&1 &
  CPID=$!
  t0=$(date +%s)
  while kill -0 "$CPID" 2>/dev/null; do
    sleep 1
    got=$(stat -c%s "$out" 2>/dev/null || echo 0)
    d=$((got - prev))
    [ "$d" -lt 0 ] && d=0          # curl 重试会把文件截断重下
    if [ "$d" -gt 0 ]; then
      if [ "$ewma" -le 0 ]; then ewma=$d; else ewma=$(( (ewma * 3 + d) / 4 )); fi
    else
      ewma=$(( ewma * 3 / 4 ))
    fi
    prev=$got
    if [ "${total:-0}" -gt 0 ]; then
      pct=$(( got * 100 / total ))
      [ "$pct" -gt 99 ] && pct=99
      if [ "$ewma" -gt 0 ]; then
        rem=$(( (total - got) / ewma ))
        [ "$rem" -lt 0 ] && rem=0
        status $(( pct * span / 100 )) "下载 $name $ver · $(mb "$got")/$(mb "$total") MB · $(rate "$ewma") · $(eta_txt "$rem")"
        log "download $name $ver: $(mb "$got")/$(mb "$total") MB ($pct%) · $(rate "$ewma") · ETA ${rem}s"
      else
        status $(( pct * span / 100 )) "下载 $name $ver · $(mb "$got")/$(mb "$total") MB · 计算速度…"
        log "download $name $ver: $(mb "$got")/$(mb "$total") MB ($pct%) · waiting for data"
      fi
    else
      status 0 "下载 $name $ver · $(mb "$got") MB · $(rate "$ewma") · 大小未知"
      log "download $name $ver: $(mb "$got") MB · $(rate "$ewma")"
    fi
  done
  wait "$CPID"
  rc=$?
  CPID=""
  return $rc
}

QODER_DIR="$DEST/qoder"
QODER_BIN="$QODER_DIR/qoderclicn"

if [ -x "$QODER_BIN" ] && "$QODER_BIN" --version 2>/dev/null | grep -q "$QODER_VER"; then
  log "qoderclicn $QODER_VER already present; skip download"
  status 100 "qoderclicn $QODER_VER 已在本机"
else
  TGZ=""
  TGZ_KEEP=0
  # 1) 先看 Ventoy 缓存：sha256 对得上就完全不走网络。
  if [ -s "$CACHE_TGZ" ] && echo "$QODER_SHA  $CACHE_TGZ" | sha256sum -c - >>"$ENGLOG" 2>&1; then
    TGZ="$CACHE_TGZ"
    TGZ_KEEP=1
    got=$(stat -c%s "$TGZ" 2>/dev/null || echo 0)
    status 85 "复用 Ventoy 缓存的 qoderclicn $QODER_VER · $(mb "$got") MB · 已校验，免下载"
    log "cache hit: verified $(basename "$TGZ") ($(mb "$got") MB), skip download"
  else
    if [ -e "$CACHE_TGZ" ]; then
      log "cache file sha256 mismatch; removing and re-downloading"
      rm -f "$CACHE_TGZ"
    fi
    # 2) 没缓存就下载；Ventoy 盘可写且空间够时直接落到缓存目录，否则落 tmpfs。
    if cache_usable; then
      # 只保留当前版本的缓存包，旧版本不占着 U 盘。
      for old in "$CACHE_DIR"/qoderclicn-linux-x64-*.tar.gz; do
        [ -f "$old" ] || continue
        [ "$old" = "$CACHE_TGZ" ] && continue
        rm -f "$old" && log "removed stale cache file $(basename "$old")"
      done
      DL="$CACHE_DIR/.qoderclicn-linux-x64-$QODER_VER.tar.gz.part"
      USE_CACHE=1
      log "cache dir ready ($(basename "$CACHE_DIR")); downloading into verified cache"
    else
      DL="$DEST/.qoderclicn-linux-x64-$QODER_VER.tar.gz.part"
      USE_CACHE=0
      log "cache unavailable or <100 MiB free; downloading to tmpfs only"
    fi
    rm -f "$DL"
    if ! download_file "$QODER_URL" "$DL" "qoderclicn" "$QODER_VER" "$CACHE_SPAN"; then
      got=$(stat -c%s "$DL" 2>/dev/null || echo 0)
      rm -f "$DL"
      die "qoderclicn 下载失败（已下 $(mb "$got") MB，见 $ENGLOG）"
    fi
    got=$(stat -c%s "$DL" 2>/dev/null || echo 0)
    status 87 "校验 qoderclicn $QODER_VER sha256 · 文件 $(mb "$got") MB"
    log "verify sha256 of $(basename "$DL") ($(mb "$got") MB)"
    if ! echo "$QODER_SHA  $DL" | sha256sum -c - >>"$ENGLOG" 2>&1; then
      rm -f "$DL"
      die "qoderclicn sha256 不匹配（见 $ENGLOG）"
    fi
    if [ "$USE_CACHE" = 1 ]; then
      if mv -f "$DL" "$CACHE_TGZ"; then
        TGZ="$CACHE_TGZ"
        TGZ_KEEP=1
        log "saved verified tarball to Ventoy cache: $(basename "$CACHE_TGZ")"
      else
        log "cache rename failed; using downloaded tmpfs copy"
        TGZ="$DL"
        TGZ_KEEP=0
      fi
    else
      TGZ="$DL"
      TGZ_KEEP=0
    fi
  fi
  got=$(stat -c%s "$TGZ" 2>/dev/null || echo 0)
  status 92 "解压 qoderclicn $QODER_VER · tar.gz $(mb "$got") MB"
  log "extract qoderclicn $QODER_VER from tar.gz ($(mb "$got") MB)"
  mkdir -p "$QODER_DIR"
  if ! tar -xzf "$TGZ" -C "$QODER_DIR" ./qoderclicn >>"$ENGLOG" 2>&1; then
    [ "$TGZ_KEEP" = 1 ] || rm -f "$TGZ"
    die "qoderclicn 解压失败（见 $ENGLOG）"
  fi
  [ "$TGZ_KEEP" = 1 ] || rm -f "$TGZ"
  chmod 755 "$QODER_BIN" 2>/dev/null || die "qoderclicn 无执行权限"
  status 96 "检查 qoderclicn $QODER_VER 可执行"
  log "check qoderclicn $QODER_VER runs"
  if ! "$QODER_BIN" --version 2>/dev/null | grep -q "$QODER_VER"; then
    die "qoderclicn 装完无法运行（版本不对）"
  fi
fi

# 包装命令：每次运行都带同一组环境与 --config-dir；凭据只留在 /run（tmpfs）。
# 单独传 --config-dir 会被本包装器覆盖，调用方只通过 QODER_CFG 指定。
cat >"$BINDIR/qoderclicn" <<EOF
#!/bin/sh
: "\${HOME:=/root}"; export HOME
export NO_BROWSER="\${NO_BROWSER:-true}"
export XDG_RUNTIME_DIR="\${XDG_RUNTIME_DIR:-/run/qoder-runtime}"
mkdir -p "\$XDG_RUNTIME_DIR" 2>/dev/null || true
chmod 700 "\$XDG_RUNTIME_DIR" 2>/dev/null || true
exec $QODER_BIN --config-dir "\${QODER_CFG:-/run/qoder-cn}" "\$@"
EOF
chmod 755 "$BINDIR/qoderclicn"
ln -sfn "$BINDIR/qoderclicn" "$BINDIR/qodercn"
ln -sfn "$BINDIR/qoderclicn" "$BINDIR/qorch-cli"

cat >"$DEST/VERSIONS.json" <<EOF
{
  "bundle": "qoder",
  "mode": "pulled-at-install-time",
  "generated_at": "$(date -Is)",
  "engines": {
    "qoder": {"version": "$QODER_VER", "sha256": "$QODER_SHA", "entry": "qoder/qoderclicn", "size_mib": $(du -sm "$DEST/qoder" | cut -f1)}
  }
}
EOF
status 100 "qoderclicn $QODER_VER 就绪"
log "ok: qoderclicn $QODER_VER -> $QODER_BIN"
