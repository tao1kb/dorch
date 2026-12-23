#!/bin/bash
# 下载透明度契约：
#   - 每次下载都要有 已下/总量 · 速度 · 剩余时间（ETA）和可读详情
#   - 覆盖 live 准备（pacman 索引/依赖）、qoderclicn 拉取、安装阶段 pacman、登录/向导接线
#   - 另做一次本地 HTTP 慢速下载功能测试：pull-engines 中途状态必须出现 MB/s 与 ETA
set -u
R="$(cd "$(dirname "$0")/.." && pwd)"
PREP="$R/payload/ventoy/prepare-live.sh"
PULL="$R/payload/ventoy/pull-engines.sh"
WIZ="$R/profile/airootfs/usr/local/bin/qorch-wizard"
LOGIN="$R/payload/ventoy/login.sh"
UI="$R/ui/main.c"
pass=0; fail=0
ck() { pass=$((pass+1)); }
ng() { fail=$((fail+1)); echo "失败: $*"; }

echo "下载透明度与 ETA"

# --- prepare-live：源索引同步 + 依赖下载 ---
grep -q 'snapshot_dir /var/lib/pacman/sync' "$PREP" && ck || ng "prepare-live 未跟踪索引下载字节"
grep -q 'snapshot_dir /var/cache/pacman/pkg' "$PREP" && ck || ng "prepare-live 未跟踪依赖包下载字节"
grep -q 'changed_bytes()' "$PREP" && ck || ng "prepare-live 缺少 changed_bytes 计算"
grep -q '^db_total_bytes()' "$PREP" && ck || ng "prepare-live 缺少索引总量查询"
grep -qi 'content-length' "$PREP" && ck || ng "prepare-live 取索引大小未用 Content-Length"
grep -q 'Total Download Size:' "$PREP" && ck || ng "prepare-live 未解析 pacman 总下载大小"
grep -q 'progress_sync' "$PREP" && grep -q 'progress_pkg' "$PREP" && ck || ng "prepare-live 未接入两段进度"
grep -q '剩约' "$PREP" && ck || ng "prepare-live 没有 ETA 文案"
grep -q 'MB/s\|KB/s' "$PREP" && ck || ng "prepare-live 没有速度文案"
grep -q 'ui-stream' "$PREP" && ck || ng "prepare-live 没有把下载详情写进瀑布流"
grep -q '正在准备安装环境' "$PREP" && grep -q "printf 'install' > \"\$RUN/ui-page\"" "$PREP" \
  && ck || ng "prepare-live 未驱动准备页标题/页面"
grep -q '"下载依赖 "\|"解析依赖 ' "$PREP" && ck || ng "prepare-live 依赖状态不显示包名/阶段"

# --- pull-engines：qoderclicn 下载 ---
grep -q '^http_total()' "$PULL" && ck || ng "pull-engines 缺少 http_total"
grep -q 'content-length' "$PULL" && grep -q 'content-range' "$PULL" && ck || ng "pull-engines 未探测文件大小"
grep -q 'stat -c%s' "$PULL" && ck || ng "pull-engines 未轮询已下字节"
grep -q 'MB/s' "$PULL" && ck || ng "pull-engines 状态没有速度"
grep -q '剩约' "$PULL" && ck || ng "pull-engines 状态没有 ETA"
grep -q 'ETA \${rem}s' "$PULL" && ck || ng "pull-engines 英文日志没有 ETA"
grep -q 'status 87 ' "$PULL" && grep -q 'status 92 ' "$PULL" && grep -q 'status 96 ' "$PULL" \
  && grep -q 'status 100 ' "$PULL" && ck || ng "pull-engines 缺少校验/解压/可执行/完成阶段状态"
grep -q 'qoderclicn 下载失败（已下' "$PULL" && ck || ng "pull-engines 下载失败未报已下大小"
grep -q 'engines-qoder.log' "$PULL" && ck || ng "pull-engines 未把 curl 详情落日志"
# Ventoy 缓存：校验后复用，重复安装不再下第二遍 ~92 MB
grep -q 'QORCH_CACHE_DIR' "$PULL" && grep -q 'CACHE_TGZ' "$PULL" && ck || ng "pull-engines 缺少 Ventoy 缓存路径"
grep -q '^cache_usable()' "$PULL" && grep -q '102400' "$PULL" && ck || ng "pull-engines 缺少缓存空间门槛"
grep -q 'cache hit: verified' "$PULL" && ck || ng "pull-engines 缺少缓存命中路径"
grep -q 'sha256sum -c' "$PULL" && ck || ng "pull-engines 复用缓存前未校验 sha256"

# --- 向导：ensure_cli 轮询 cli-status，安装阶段有 ETA ---
grep -q 'while kill -0 "\$eid"' "$WIZ" && ck || ng "ensure_cli 未边跑边刷新进度"
grep -q 'read -r p || p=""' "$WIZ" && grep -q 'ui_pct "\$p" "\$l"' "$WIZ" \
  && ck || ng "ensure_cli 未把 cli-status 映射到进度页"
grep -q 'ui_stream$' "$WIZ" && ck || ng "ensure_cli 未刷新瀑布流"
grep -q 'Total Download Size:' "$WIZ" && grep -q '剩约 %d 分' "$WIZ" && grep -q '剩约 %d 秒' "$WIZ" \
  && ck || ng "stage_install 缺少本批总量/ETA"
grep -q '本批下载' "$WIZ" && grep -q 'MB/s' "$WIZ" && ck || ng "stage_install 缺少下载详情/速度"

# 向导瀑布流过滤器：放行带时间戳的引擎进度，继续压掉裸 qoderclicn 噪声和 URL
T=$(mktemp -d /tmp/qorch-dl.XXXXXX)
trap 'rm -rf "$T"; [ -n "${SRV_PID:-}" ] && kill "$SRV_PID" 2>/dev/null || true' EXIT
sed -n '/^ui_stream_filter() {/,/^}/p' "$WIZ" > "$T/filter.sh"
. "$T/filter.sh"
prog_ok=$(printf '[12:34:56] engines: download qoderclicn 1.2.4: 45.2/91.6 MB (49%%) · 3.4 MB/s · ETA 16s\n' \
  | ui_stream_filter | grep -c 'ETA 16s')
[ "$prog_ok" = 1 ] && ck || ng "界面过滤器把带时间戳的下载进度滤掉了"
raw=$(printf 'qoderclicn raw upstream noise\n[12:34:56] https://qoder.cn/device?machine_token=LEAK\n' \
  | ui_stream_filter)
[ -z "$raw" ] && ck || ng "界面过滤器漏出 qoderclicn 裸行或敏感 URL：$raw"

# --- 登录/UI 接线 ---
grep -q '现场下载 qoderclicn 1.2.4（约 92 MB）并校验 sha256' "$LOGIN" && ck || ng "登录页未说明下载大小与校验"
grep -q "printf 'install' > \"\$RUN/ui-page\"" "$LOGIN" && ck || ng "登录前下载未指向准备页"
grep -q '手机相机或浏览器扫这一屏都行' "$UI" && ck || ng "登录页缺少浏览器扫码文案"
grep -q '大小、速度、剩余时间实时更新' "$UI" && ck || ng "准备页缺少透明下载提示"
grep -q 'if (strcmp(cur_page, "prog") == 0 || strcmp(cur_page, "install") == 0)' "$UI" \
  && ck || ng "安装/准备页 tick 未同时刷新状态与瀑布流"
grep -q 'load_page_text();' "$UI" && ck || ng "准备页/登录页不读取动态标题"

# --- 功能：慢速本地 HTTP 服务，实测 pull-engines 中途输出速度与 ETA ---
mkdir -p "$T/src" "$T/run" "$T/bin" "$T/engines"
cat > "$T/src/qoderclicn" <<'MOCK'
#!/bin/sh
echo "qoderclicn 1.2.4"
MOCK
chmod 755 "$T/src/qoderclicn"
dd if=/dev/urandom of="$T/src/pad.bin" bs=1M count=4 status=none 2>/dev/null
tar -czf "$T/pkg.tar.gz" -C "$T/src" ./qoderclicn ./pad.bin
SHA=$(sha256sum "$T/pkg.tar.gz" | cut -d' ' -f1)

cat > "$T/serve.py" <<'PY'
import http.server, sys, time
path, portf = sys.argv[1], sys.argv[2]
data = open(path, 'rb').read()
class H(http.server.BaseHTTPRequestHandler):
    def do_HEAD(self):
        self.send_response(200)
        self.send_header('Content-Length', str(len(data)))
        self.end_headers()
    def do_GET(self):
        self.send_response(200)
        self.send_header('Content-Length', str(len(data)))
        self.end_headers()
        for i in range(0, len(data), 32768):
            try:
                self.wfile.write(data[i:i+32768]); self.wfile.flush()
            except (BrokenPipeError, ConnectionResetError):
                return
            time.sleep(0.018)
    def log_message(self, *a): pass
s = http.server.HTTPServer(('127.0.0.1', 0), H)
open(portf, 'w').write(str(s.server_port))
s.serve_forever()
PY
python3 "$T/serve.py" "$T/pkg.tar.gz" "$T/port" >/dev/null 2>&1 &
SRV_PID=$!
for _ in $(seq 1 50); do [ -s "$T/port" ] && break; sleep 0.1; done
PORT=$(cat "$T/port" 2>/dev/null)
[ -n "$PORT" ] || { ng "本地测试 HTTP 服务没起来"; PORT=1; }

if [ "$PORT" != 1 ]; then
  QODER_SHA="$SHA" QODER_VER=1.2.4 QODER_URL="http://127.0.0.1:$PORT/qoderclicn-linux-x64.tar.gz" \
    QORCH_RUN_DIR="$T/run" QORCH_BINDIR="$T/bin" \
    bash "$PULL" "$T/engines" >"$T/out" 2>&1 &
  PID=$!
  saw_progress=0
  while kill -0 "$PID" 2>/dev/null; do
    if [ -f "$T/run/cli-status.txt" ] && grep -q 'MB/s' "$T/run/cli-status.txt" \
       && grep -q '剩约' "$T/run/cli-status.txt"; then
      saw_progress=1
    fi
    sleep 0.2
  done
  wait "$PID"; rc=$?
  [ "$rc" -eq 0 ] && ck || { ng "pull-engines 本地下载应成功，rc=$rc"; tail -8 "$T/out"; }
  [ "$saw_progress" = 1 ] && ck || ng "下载中途状态未出现 MB/s 与 剩约 ETA"
  grep -q 'ETA [0-9]*s' "$T/out" && ck || ng "引擎日志没有 ETA"
  grep -q 'download qoderclicn 1.2.4: .* MB/s' "$T/out" && ck || ng "引擎日志没有速度详情"
  [ -f "$T/run/engines-qoder.log" ] && ck || ng "缺少 curl 详情日志 engines-qoder.log"
  [ "$(head -1 "$T/run/cli-status.txt")" = 100 ] && grep -q '就绪' "$T/run/cli-status.txt" \
    && ck || ng "完成后 cli-status 不是 100/就绪"
  [ -x "$T/bin/qoderclicn" ] && ck || ng "未生成 qoderclicn 包装命令"
  [ -x "$T/engines/qoder/qoderclicn" ] && ck || ng "未解出 qoderclicn"
  "$T/bin/qoderclicn" --version 2>/dev/null | grep -q 1.2.4 && ck || ng "包装命令跑不起来"
  grep -q '"version": "1.2.4"' "$T/engines/VERSIONS.json" && grep -q "$SHA" "$T/engines/VERSIONS.json" \
    && ck || ng "VERSIONS.json 缺版本/校验和"
  ! ls "$T/engines"/*.part >/dev/null 2>&1 && ck || ng "下载临时文件未清理"
fi

# --- 功能：qoderclicn 安装包 Ventoy 缓存复用（省掉重复下载） ---
mkdir -p "$T/cache" "$T/run2" "$T/bin2" "$T/eng2" "$T/run3" "$T/bin3" "$T/eng3" \
         "$T/run4" "$T/bin4" "$T/eng4" "$T/run5" "$T/bin5" "$T/eng5"
CACHE_TGZ="$T/cache/qoderclicn-linux-x64-1.2.4.tar.gz"

# 1) 首次下载：校验通过后把安装包留在缓存目录
QODER_SHA="$SHA" QODER_VER=1.2.4 QODER_URL="http://127.0.0.1:$PORT/qoderclicn-linux-x64.tar.gz" \
  QORCH_RUN_DIR="$T/run2" QORCH_BINDIR="$T/bin2" QORCH_CACHE_DIR="$T/cache" \
  bash "$PULL" "$T/eng2" >"$T/out2" 2>&1
rc=$?
[ "$rc" -eq 0 ] && ck || { ng "缓存首次下载失败 rc=$rc"; tail -8 "$T/out2"; }
[ -s "$CACHE_TGZ" ] && [ "$(sha256sum "$CACHE_TGZ" | cut -d' ' -f1)" = "$SHA" ] && ck \
  || ng "首次下载后缓存目录没有校验通过的安装包"
grep -q 'saved verified tarball to Ventoy cache' "$T/out2" && ck || ng "日志没说明安装包已存缓存"
! ls "$T/cache"/*.part >/dev/null 2>&1 && ck || ng "缓存目录残留 .part"

# 2) 缓存命中：URL 指向死端口也必须成功，证明没有重复下载
QODER_SHA="$SHA" QODER_VER=1.2.4 QODER_URL="http://127.0.0.1:1/qoderclicn-linux-x64.tar.gz" \
  QORCH_RUN_DIR="$T/run3" QORCH_BINDIR="$T/bin3" QORCH_CACHE_DIR="$T/cache" \
  bash "$PULL" "$T/eng3" >"$T/out3" 2>&1
rc=$?
[ "$rc" -eq 0 ] && ck || { ng "缓存命中仍失败 rc=$rc"; tail -8 "$T/out3"; }
grep -q 'cache hit: verified' "$T/out3" && grep -q 'skip download' "$T/out3" && ck \
  || ng "缓存命中日志缺失"
! grep -q 'download qoderclicn' "$T/out3" && ck || ng "缓存命中时仍走了下载流程"
[ -x "$T/eng3/qoder/qoderclicn" ] && ck || ng "缓存命中后未解出 qoderclicn"
[ "$(head -1 "$T/run3/cli-status.txt")" = 100 ] && ck || ng "缓存命中后状态不是 100"
[ -s "$CACHE_TGZ" ] && ck || ng "缓存命中解压后把缓存包删了"

# 3) 缓存损坏：sha256 不匹配要清掉重下，并把好包写回缓存
printf 'corrupt-cache' > "$CACHE_TGZ"
QODER_SHA="$SHA" QODER_VER=1.2.4 QODER_URL="http://127.0.0.1:$PORT/qoderclicn-linux-x64.tar.gz" \
  QORCH_RUN_DIR="$T/run4" QORCH_BINDIR="$T/bin4" QORCH_CACHE_DIR="$T/cache" \
  bash "$PULL" "$T/eng4" >"$T/out4" 2>&1
rc=$?
[ "$rc" -eq 0 ] && ck || { ng "坏缓存恢复失败 rc=$rc"; tail -8 "$T/out4"; }
grep -q 'cache file sha256 mismatch' "$T/out4" && ck || ng "坏缓存没有记录重新下载原因"
grep -q 'download qoderclicn' "$T/out4" && ck || ng "坏缓存后没有重新下载"
[ "$(sha256sum "$CACHE_TGZ" | cut -d' ' -f1)" = "$SHA" ] && ck || ng "坏缓存未被好包覆盖"
[ -x "$T/eng4/qoder/qoderclicn" ] && ck || ng "坏缓存恢复后未解出 qoderclicn"

# 4) 缓存路径不可用：自动退回 tmpfs，不因缓存问题阻塞安装
: > "$T/not-a-dir"
QODER_SHA="$SHA" QODER_VER=1.2.4 QODER_URL="http://127.0.0.1:$PORT/qoderclicn-linux-x64.tar.gz" \
  QORCH_RUN_DIR="$T/run5" QORCH_BINDIR="$T/bin5" QORCH_CACHE_DIR="$T/not-a-dir" \
  bash "$PULL" "$T/eng5" >"$T/out5" 2>&1
rc=$?
[ "$rc" -eq 0 ] && ck || { ng "缓存不可用时未能退回 tmpfs rc=$rc"; tail -8 "$T/out5"; }
grep -q 'cache unavailable' "$T/out5" && ck || ng "缓存不可用时没有日志说明"
[ -x "$T/eng5/qoder/qoderclicn" ] && ck || ng "缓存不可用时未解出 qoderclicn"

printf '下载透明度单测：%d 通过，%d 失败\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
