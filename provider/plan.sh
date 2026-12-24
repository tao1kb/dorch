#!/usr/bin/env bash
# qorch · archinstall 配置生成
#
# 探针 → 提示词 → qoderclicn -p --output-format json → 抽 JSON → 补机械字段 → 安全校验 → archinstall.json
#
# 设计原则（审计 2026-12-19 之后）：
#   - 模型直接产出 archinstall 的 config 结构，字段名用官方的那一套。
#   - 脚本只做两件事：补机械字段（obj_id/sector_size/start/dev_path 这类
#     不该让语言模型算的东西），和安全校验。不做语义翻译 —— 之前那层
#     plan2archinstall.py 就是翻译层，它引入了 5 个 KeyError。
#   - 密码不进这个文件。密码由向导写进 creds.json（--creds）。
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
OUT="$(pwd)/archinstall.json"
HW=""
DISK=""
MODEL=""
TIMEOUT=600
ESPSIZE=512
WORKDIR="$(mktemp -d /tmp/qorch-plan.XXXXXX)"

usage() {
  cat <<'EOF'
用法: plan.sh [选项]
  --out <path>     输出 archinstall 配置（默认 ./archinstall.json）
  --hw <path>      复用已有探针快照，不重新采集
  --disk <dev>     锁定目标盘（向导里用户已选的盘），模型不得另选
  --model <id>     指定模型
  --timeout <秒>   单次调用超时（默认 600）
  --workdir <dir>  模型工作目录（默认临时目录）
EOF
}

while [ $# -gt 0 ]; do
  case "$1" in
    --out) OUT="$2"; shift 2 ;;
    --hw) HW="$2"; shift 2 ;;
    --disk) DISK="$2"; shift 2 ;;
    --model) MODEL="$2"; shift 2 ;;
    --timeout) TIMEOUT="$2"; shift 2 ;;
    --workdir) WORKDIR="$2"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "未知参数：$1" >&2; exit 64 ;;
  esac
done

say() { printf '\033[1;34m[qorch]\033[0m %s\n' "$*" >&2; }
die() { printf '\033[1;31m[qorch]\033[0m %s\n' "$*" >&2; exit 1; }

# ---------- 0. 前置检查 ----------
command -v qoderclicn >/dev/null || die "找不到 qoderclicn，先跑 qorch-engines（现场拉取）"
command -v python3 >/dev/null || die "缺少 python3"

# qoderclicn 直接使用扫码登录态（<config>/.auth/user）；没有就提前说清楚，
# 别让调用失败被误诊成"模型没有输出"。
QODER_CFG=${QODER_CFG:-/run/qoder-cn}
if [ ! -s "$QODER_CFG/.auth/user" ] && [ -z "${QODERCN_PERSONAL_ACCESS_TOKEN:-}" ]; then
  die "qoderclicn 未登录：先扫码登录（向导 qorch-login），或运行 qoderclicn login"
fi
say "qoderclicn 登录态已就绪"

# ---------- 1. 探针 ----------
if [ -z "$HW" ]; then
  HW="$WORKDIR/probe.json"
  say "采集硬件快照…"
  "$HERE/probe.sh" > "$HW"
fi
say "快照：$HW"

# ---------- 2. 提示词 ----------
PROMPT="$WORKDIR/prompt.txt"
python3 - "$HW" "$PROMPT" "${DISK:-}" <<'PY'
import json, sys

hw = json.load(open(sys.argv[1], encoding="utf-8"))
pinned = (sys.argv[3] if len(sys.argv) > 3 else "").strip()
if pinned:
    known = {d.get("device") for d in hw.get("disks") or []}
    if pinned not in known:
        print(f"锁定的目标盘 {pinned} 不在探针结果里", file=sys.stderr)
        sys.exit(2)

rules = """
你是 qorch 的 archinstall 配置生成器。唯一产物是一份 JSON，直接喂给
`archinstall --config`。不执行命令，不解释，不输出 JSON 之外的任何文字。

这份配置描述的是一台全新的整机安装：目标盘会被完全擦除。

硬性约束（违反任一条会被校验器否决，草案作废）：
1. disk_config.device_modifications[0].device 必须是 probe 里的某块整盘，
   wipe 必须为 true。不支持双系统、不支持保留原有数据。
2. 分区表用 GPT。第一个分区必须是 fat32、挂 /boot、flags 为 ["boot"]、
   length 512 MiB —— UEFI 的 ESP。
3. 剩下全部空间给根分区：btrfs 或 ext4 或 xfs，三选一，不要混用。
   根分区 mountpoint 必须是 "/"。
4. 根分区若用 btrfs，btrfs 必须写空数组 [] —— 交给 archinstall 按官方默认布局
   建子卷（本地 4.5 实测建出 @ @home @log @pkg @snapshots，根落 @）。
   禁止自己写 @home / @log / @pkg / @snapshots 等自定义 subvolume 列表，
   也不要单独切 /var（上游有明确警告）。空数组不等于单根，别指望它单根。
5. 不要写 LUKS、不要写 encryption。
6. packages 只写 Arch 官方仓库的真实包名，必须包含 base、linux、linux-firmware、
   sudo、networkmanager。禁止任何 shell 字符、空格、版本号。
   （别自作主张加编辑器/字体/显卡包：向导按桌面路径补，模型补了也是重复。）
7. 不要写 users、root_enc_password、password 之类的凭据字段 —— 密码由向导
   单独写进 creds 文件。你在 JSON 里一旦出现密码字段，草案作废。
8. hostname 小写字母数字连字符；timezone 用真实时区名；locale_config 里
   sys_lang 用 zh_CN、sys_enc 用 UTF-8、kb_layout 用 us。
   目标系统语言是简体中文（/etc/locale.conf 为 LANG=zh_CN.UTF-8）；
   桌面中文和输入法依赖它，lvgl 中文走打包字体。纯文本 TTY 可能缺 CJK 字形，
   但桌面是主路径，接受这个代价。
9. bootloader 用 Systemd-boot（UEFI）。kernels 用 ["linux"]。
10. profile_config：desktop 只能是 KDE Plasma / GNOME / Xfce4，或者 null（不装桌面）。
    装桌面就配 sddm（KDE）、gdm（GNOME）或 lightdm-gtk-greeter（Xfce4）。
    注意：用户在向导里已经现场选过桌面（desktop.choice），你的 desktop 会被
    覆盖成那个选择——不要自作主张给 null，按用户选的写。
    profile_config.gfx_driver 同样由脚本按硬件快照覆盖，你不要填，填了也会被改。
11. 磁盘选择：%s

你只需要给这些字段，其余机械字段（obj_id、sector_size、start、dev_path、
status、type、mount_options）由脚本补齐，给了也会被覆盖：

{
  "script": "guided",
  "hostname": "qorch",
  "timezone": "Asia/Shanghai",
  "locale_config": {"sys_lang": "zh_CN", "sys_enc": "UTF-8", "kb_layout": "us"},
  "kernels": ["linux"],
  "bootloader_config": {"bootloader": "Systemd-boot", "uki": false, "removable": false},
  "disk_config": {
    "config_type": "manual_partitioning",
    "device_modifications": [{
      "device": "/dev/vda",
      "wipe": true,
      "partitions": [
        {"length": 512, "unit": "MiB", "fs_type": "fat32", "mountpoint": "/boot", "flags": ["boot"]},
        {"length": "rest", "unit": "MiB", "fs_type": "btrfs", "mountpoint": "/",
         "btrfs": []}
      ]
    }]
  },
  "packages": ["base", "linux", "linux-firmware", "sudo", "networkmanager"],
  "profile_config": null,
  "swap": {"enabled": true, "algorithm": "zstd"},
  "services": ["NetworkManager"]
}

根分区 length 写字符串 "rest"，表示吃掉剩余空间。其它分区 length 用 MiB 整数。
""" % ((f"用户已在向导里选定 {pinned}，device 必须是这块盘，不要考虑其它盘。")
       if pinned else
       ("优先选没有已挂载分区、容量 >= 20GiB 的盘；只有一块候选就选它；"
        "多块时选容量最大的。"))

open(sys.argv[2], "w", encoding="utf-8").write(
    rules + "\n=== 硬件快照（唯一事实来源）===\n" +
    json.dumps(hw, ensure_ascii=False, indent=2, sort_keys=True))
PY

say "提示词 $(wc -c < "$PROMPT") 字节，调用模型…"
PROMPT_TEXT=$(cat "$PROMPT")

# ---------- 3. 调用 ----------
SETTINGS='{"permissions":{"trustDirectories":["/run/qorch","/run/qoder-cn"]},"general":{"enableAutoUpdate":false},"privacy":{"usageStatisticsEnabled":false},"aiCodeStatistics":{"enabled":false},"ui":{"showHomeDirectoryWarning":false}}'
RAW="$WORKDIR/raw.txt"
ERR="$WORKDIR/err.txt"
QARGS=(-p "$PROMPT_TEXT" --output-format json --max-turns 30
  --no-session-persistence --tools "" --permission-mode default
  --settings "$SETTINGS")
if [ -n "$MODEL" ]; then QARGS+=(--model "$MODEL"); fi
set +e
timeout "$TIMEOUT" qoderclicn "${QARGS[@]}" > "$RAW" 2>"$ERR"
rc=$?
set -e
if [ $rc -ne 0 ]; then
  # JSON 模式下 qoderclicn 可能把错误信封写到 stdout（RAW），只打印 stderr 会得到空诊断。
  # 两边都看，但先脱敏（URL/token/凭据）并截断，避免日志落敏感内容。
  python3 - "$RAW" "$ERR" "$rc" <<'PY' >&2 || true
import json, re, sys

raw_path, err_path, rc = sys.argv[1], sys.argv[2], sys.argv[3]

def clean(s):
    s = re.sub(r'\x1b\[[0-9;]*[A-Za-z]', '', str(s))
    s = re.sub(r'https?://\S+', '<url>', s)
    s = re.sub(r'(?i)\b(machine_token|access_token|refresh_token|id_token|token|api[_-]?key|secret|password|authorization)\b\s*[:=]\s*[^\s,;"]+', r'\1=<redacted>', s)
    s = re.sub(r'(?i)bearer\s+\S+', 'Bearer <redacted>', s)
    s = re.sub(r'\bsk-[A-Za-z0-9_-]{6,}', '<redacted>', s)
    return s.strip()

def clip(s, n=400):
    s = clean(s)
    return s if len(s) <= n else s[:n] + '...'

raw = open(raw_path, encoding='utf-8', errors='replace').read()
err = open(err_path, encoding='utf-8', errors='replace').read()
env = None
try:
    d = json.loads(raw)
    if isinstance(d, dict):
        env = d
except Exception:
    for line in reversed(raw.splitlines()):
        line = line.strip()
        if line.startswith('{'):
            try:
                d = json.loads(line)
                if isinstance(d, dict):
                    env = d
                    break
            except Exception:
                pass

summary = {
    "rc": int(rc),
    "raw_bytes": len(raw.encode('utf-8', 'replace')),
    "stderr_bytes": len(err.encode('utf-8', 'replace')),
}
if isinstance(env, dict):
    for k in ("type", "subtype", "is_error", "error_code", "terminal_reason"):
        if k in env:
            summary[k] = env[k]
    parts = []
    errs = env.get("errors")
    if isinstance(errs, list):
        parts.extend(clip(x, 300) for x in errs)
    for k in ("error_message", "error", "result"):
        v = env.get(k)
        if isinstance(v, str) and v.strip():
            s = clip(v, 400)
            if s not in parts:
                parts.append(s)
        elif isinstance(v, dict) and k == "error":
            s = clip(json.dumps(v, ensure_ascii=False), 400)
            if s not in parts:
                parts.append(s)
    if parts:
        summary["message"] = " | ".join(parts)[:900]
    print("[qorch] model error envelope: " + json.dumps(summary, ensure_ascii=False))
else:
    if raw.strip():
        summary["stdout_tail"] = clip(raw[-1200:], 900)
    print("[qorch] model error summary: " + json.dumps(summary, ensure_ascii=False))
if err.strip():
    print("[qorch] model stderr tail: " + clip(err[-1200:], 900))
PY
  if grep -qiE 'not logged in|please run /login|login required|auth_required|auth_expired' "$ERR" "$RAW" 2>/dev/null; then
    die "qoderclicn 未登录或登录已过期：重新扫码登录（qorch-login），或运行 qoderclicn login"
  fi
  if grep -qiE 'updating your saved login|CREDENTIAL_LOCK_FAILED' "$RAW" "$ERR" 2>/dev/null; then
    die "qoderclicn 登录存储被占用（登录流程未正常退出？）：等几秒重试，或重新扫码登录"
  fi
  die "qoderclicn 调用失败（rc=$rc），原始响应在 $RAW，见上方诊断"
fi
[ -s "$RAW" ] || die "模型没有输出"

# ---------- 4. 抽取 JSON ----------
CFG_TMP="$WORKDIR/cfg.raw.json"
EXTRACT_ERR="$WORKDIR/extract.err"
if ! python3 - "$RAW" "$CFG_TMP" "$EXTRACT_ERR" <<'PY'
import json, re, sys

raw_path, out_path, err_path = sys.argv[1], sys.argv[2], sys.argv[3]
raw = open(raw_path, encoding="utf-8", errors="replace").read()

def fail(msg):
    open(err_path, "w", encoding="utf-8").write(msg + "\n")
    print(msg, file=sys.stderr)
    sys.exit(1)

def clean_msg(s):
    s = re.sub(r'\x1b\[[0-9;]*[A-Za-z]', '', str(s))
    s = re.sub(r'https?://\S+', '<url>', s)
    s = re.sub(r'(?i)\b(machine_token|access_token|refresh_token|id_token|token|api[_-]?key|secret|password)\b\s*[:=]\s*[^\s,;"]+', r'\1=<redacted>', s)
    s = re.sub(r'(?i)bearer\s+\S+', 'Bearer <redacted>', s)
    s = re.sub(r'\bsk-[A-Za-z0-9_-]{6,}', '<redacted>', s)
    return s[:800]

def env_error(env):
    parts = []
    errs = env.get("errors")
    if isinstance(errs, list):
        parts.extend(str(x) for x in errs if str(x).strip())
    for k in ("error_message", "error", "result"):
        v = env.get(k)
        if isinstance(v, (str, dict)) and v:
            s = json.dumps(v, ensure_ascii=False) if isinstance(v, dict) else v
            if s not in parts:
                parts.append(s)
    if not parts:
        for k in ("error_code", "subtype"):
            if env.get(k):
                parts.append(str(env[k]))
    return clean_msg(" | ".join(parts))

def load_env(text):
    try:
        d = json.loads(text)
        if isinstance(d, dict):
            return d
    except Exception:
        pass
    for line in reversed(text.splitlines()):
        line = line.strip()
        if line.startswith("{"):
            try:
                d = json.loads(line)
                if isinstance(d, dict):
                    return d
            except Exception:
                pass
    return None

def write_cfg(obj, how):
    json.dump(obj, open(out_path, "w", encoding="utf-8"), ensure_ascii=False, indent=2)
    print("extracted " + how, file=sys.stderr)
    sys.exit(0)

env = load_env(raw)
text = raw
if isinstance(env, dict):
    if env.get("is_error") is True:
        fail("qoderclicn 返回错误: %s" % (env_error(env) or "unknown error"))
    so = env.get("structured_output")
    if isinstance(so, dict) and "disk_config" in so:
        write_cfg(so, "structured_output")
    if isinstance(so, str):
        try:
            so_obj = json.loads(so)
            if isinstance(so_obj, dict) and "disk_config" in so_obj:
                write_cfg(so_obj, "structured_output")
        except Exception:
            pass
    r = env.get("result")
    if isinstance(r, str):
        text = r
    elif isinstance(r, dict):
        if "disk_config" in r:
            write_cfg(r, "result")
        for k in ("content", "text"):
            if isinstance(r.get(k), str):
                text = r[k]
                break
    else:
        # 旧引擎兼容：{"result":{"content":...}} / data.choices[0].message.content
        data = env.get("data")
        if isinstance(data, dict):
            ch = data.get("choices") or []
            if ch and isinstance(ch[0], dict):
                msg = ch[0].get("message") or {}
                if isinstance(msg.get("content"), str):
                    text = msg["content"]

cands = []
for m in re.finditer(r"```(?:json)?\s*(\{.*?\})\s*```", text, re.S):
    cands.append(m.group(1))
for start in [i for i, ch in enumerate(text) if ch == "{"]:
    depth, in_str, esc = 0, False, False
    for j in range(start, len(text)):
        ch = text[j]
        if in_str:
            if esc:
                esc = False
            elif ch == "\\":
                esc = True
            elif ch == '"':
                in_str = False
        elif ch == '"':
            in_str = True
        elif ch == "{":
            depth += 1
        elif ch == "}":
            depth -= 1
            if depth == 0:
                cands.append(text[start:j + 1])
                break

for c in cands:
    try:
        obj = json.loads(c)
    except Exception:
        continue
    if isinstance(obj, dict) and "disk_config" in obj:
        write_cfg(obj, "json")

fail("模型输出里找不到含 disk_config 的 JSON")
PY
then
  [ -s "$EXTRACT_ERR" ] && cat "$EXTRACT_ERR" >&2 || true
  die "模型输出无法解析为 archinstall 配置（登录过期？模型报错？）"
fi

# ---------- 5. 补机械字段 ----------
# 这些值不该由语言模型算：uuid、扇区大小、分区起点、dev_path、状态。
# 覆盖而不是信任模型给的值 —— 模型给错了也不会污染磁盘。
python3 - "$CFG_TMP" "$ESPSIZE" "$HW" "$DISK" <<'PY'
import json, sys, uuid

path, esp_mib = sys.argv[1], int(sys.argv[2])
hw_path, disk_dev = sys.argv[3], sys.argv[4]
disk_mib = 0
if hw_path and disk_dev:
    try:
        hw = json.load(open(hw_path, encoding="utf-8"))
        for d in hw.get("disks") or []:
            if d.get("device") == disk_dev:
                disk_mib = int(round(float(d.get("sizeGiB") or 0) * 1024))
                break
    except Exception as e:
        sys.exit(f"读探针失败：{e}")
cfg = json.load(open(path, encoding="utf-8"))

if not isinstance(cfg.get("disk_config"), dict):
    sys.exit("disk_config 缺失")
mods = cfg["disk_config"].get("device_modifications") or []
if len(mods) != 1:
    sys.exit(f"只允许一块目标盘，实际 {len(mods)}")
if not cfg["disk_config"].get("config_type"):
    cfg["disk_config"]["config_type"] = "manual_partitioning"

mod = mods[0]
parts = mod.get("partitions") or []
if not parts:
    sys.exit("没有任何分区")

cursor = 1  # MiB，GPT 之后第一个可用位置
out = []
for i, p in enumerate(parts):
    length = p.get("length")
    unit = (p.get("unit") or "MiB")
    if length != "rest":
        # 模型可能只给数字，也可能给 "512MiB"
        if isinstance(length, str):
            s = length.strip().lower()
            for suf, mul in (("gib", 1024), ("mib", 1)):
                if s.endswith(suf):
                    length = float(s[:-3]) * mul
                    break
            else:
                length = float(s)
        if unit.lower() == "gib":
            length = float(length) * 1024
        length = int(round(float(length)))
    out.append((p, length))
    if length != "rest":
        cursor += length

# 最后一个分区如果没写 "rest"，把余量给它，避免手算漏掉尾部空间
last_p, last_len = out[-1]
if last_len != "rest":
    out[-1] = (last_p, "rest")

partitions = []
cursor = 1
for idx, (p, length) in enumerate(out):
    fs = (p.get("fs_type") or "").lower()
    mnt = p.get("mountpoint")
    if length == "rest":
        if not disk_mib:
            sys.exit("目标盘容量未知，无法把 rest 换算成精确值")
        length = disk_mib - cursor - 1  # 末尾留 1 MiB 对齐余量
        if length <= 0:
            sys.exit(f"rest 换算结果 {length} MiB，空间不足")
    size_obj = {"value": int(length), "unit": "MiB",
                "sector_size": {"value": 512, "unit": "B"}}
    entry = {
        "obj_id": str(uuid.uuid4()),
        "status": "create",
        "type": "primary",
        "start": {"value": cursor, "unit": "MiB",
                  "sector_size": {"value": 512, "unit": "B"}},
        "size": size_obj,
        "fs_type": fs,
        "mountpoint": mnt,
        "mount_options": list(p.get("mount_options") or []),
        "flags": list(p.get("flags") or []),
        "btrfs": list(p.get("btrfs") or []),
        "dev_path": None,
    }
    partitions.append(entry)
    if length != "rest":
        cursor += length

# ESP 必须是第一个分区
if partitions[0]["fs_type"] != "fat32" or partitions[0]["mountpoint"] != "/boot":
    sys.exit("第一个分区必须是 fat32 的 /boot（ESP）")
if int(partitions[0]["size"]["value"]) != esp_mib:
    partitions[0]["size"]["value"] = esp_mib
# archinstall 用 PartitionFlag.ESP 识别 EFI 分区（is_efi 只看 ESP，不看 boot）
partitions[0]["flags"] = ["boot", "esp"]

_total = sum(int(p["size"]["value"]) for p in partitions)
if disk_mib and _total + 1 > disk_mib:
    sys.exit(f"分区总长 {_total} MiB 超出盘容量 {disk_mib} MiB")

mod["device"] = mod.get("device")
mod["wipe"] = True
mod["partitions"] = partitions
cfg["disk_config"]["device_modifications"] = [mod]

# 顶层补齐：这些字段 archinstall 允许省略，写明更稳
cfg.setdefault("script", "guided")
cfg.setdefault("silent", False)
cfg.setdefault("ntp", True)
cfg.setdefault("offline", False)
cfg.setdefault("no_pkg_lookups", False)
cfg.setdefault("kernels", ["linux"])
cfg.setdefault("mirror_config", {})
cfg.setdefault("network_config", {"type": "nm"})
cfg.setdefault("pacman_config", {"parallel_downloads": 5, "color": False})
# 目标系统语言固定简体中文：不信任模型偶发写回 en_US，和 stage_bundle 的
# /etc/locale.conf=zh_CN.UTF-8 保持一致，确认页摘要才不会显示成英文。
loc = cfg.get("locale_config")
if not isinstance(loc, dict):
    loc = {}
loc["sys_lang"] = "zh_CN"
loc["sys_enc"] = "UTF-8"
if not loc.get("kb_layout"):
    loc["kb_layout"] = "us"
cfg["locale_config"] = loc
cfg.pop("users", None)
cfg.pop("root_enc_password", None)
cfg.pop("!root-password", None)
cfg.pop("!users", None)

json.dump(cfg, open(path, "w", encoding="utf-8"), ensure_ascii=False, indent=2)
print(f"normalized {len(partitions)} partitions on {mod['device']}", file=sys.stderr)
PY

# ---------- 6. 安全校验 ----------
say "校验配置…"
if ! python3 "$HERE/validate.py" "$CFG_TMP" --hw "$HW"; then
  cp "$CFG_TMP" "${OUT%.json}.rejected.json" 2>/dev/null || true
  die "配置未通过校验，已留证到 ${OUT%.json}.rejected.json；不写盘"
fi

# 按路径注入，不对所有路径都注入同一组包：
#   qrencode + freetype2 + wqy-microhei —— 只有"无桌面"那条路会起 tty9 的 lvgl
#     首启界面和二维码：firstboot-login 用 qrencode 画 PNG；qorch-ui 动态链
#     libfreetype.so.6（连带 libpng/libbrotli/bzip2/zlib），缺了开机 tty9 无限
#     重启（实测 61 次）；wqy-microhei 是 UI 写死的字体路径。
#   qoderclicn 是原生二进制，不需要 nodejs；桌面路径不启 lvgl 单元，这三包不装。
# 这些必须在**封口之前**进包列表——封口是最后一步，封口后一改就 hash 不符、dry-run 拒装。
# 桌面选择文件：向导写在 /run/qorch/desktop.choice；单测要换路径，留一个覆盖口。
DESKTOP_CHOICE_FILE=${QORCH_DESKTOP_CHOICE_FILE:-/run/qorch/desktop.choice}
python3 - "$CFG_TMP" "$DESKTOP_CHOICE_FILE" <<'PY' || die "cannot add packages"
import json, sys
p, choicefile = sys.argv[1], sys.argv[2]
try:
    choice = open(choicefile, encoding="utf-8").read().strip()
except OSError:
    choice = ""
if choice not in ("kde", "gnome", "xfce"):
    choice = "none"          # 没写/写坏都按无桌面处理，和向导的兜底一致
c = json.load(open(p, encoding="utf-8"))
pk = list(c.get("packages") or [])
need = []
if choice == "none":
    need += ["qrencode", "freetype2", "wqy-microhei"]
for n in need:
    if n not in pk:
        pk.append(n)
c["packages"] = pk
json.dump(c, open(p, "w", encoding="utf-8"), ensure_ascii=False, indent=2)
print(f"packages[desktop={choice}]:", " ".join(pk), file=sys.stderr)
PY

# ---------- 5.5 桌面：以现场选择为准 ----------
# 模型可以自己挑 null，但它看不到用户在向导里选了什么。桌面决定登录管理器和
# 包组，必须在封口之前写死，否则顶层补齐再补也补不回 sddm/输入法/字体。
CHOICE="$(cat "${QORCH_DESKTOP_CHOICE_FILE:-/run/qorch/desktop.choice}" 2>/dev/null || echo none)"
case "$CHOICE" in kde|gnome|xfce|none) ;; *) say "未知 desktop.choice=$CHOICE，按 none 处理"; CHOICE=none ;; esac
say "桌面选择：$CHOICE"

python3 - "$CFG_TMP" "$CHOICE" "$HW" "$HERE" <<'PY' || die "cannot apply desktop choice"
import json, sys

p, choice, hwpath, here = sys.argv[1], sys.argv[2], sys.argv[3], sys.argv[4]
sys.path.insert(0, here)
# 显卡档位在 gfx.py 里（可单测，见 tests/test_gfx.py）；plan.sh 只负责调用。
# 口径：只有整机纯 NVIDIA 才切，AMD/Intel 留在 All open-source。
from gfx import pick_gfx
GFX = pick_gfx(hwpath)

c = json.load(open(p, encoding="utf-8"))
# (profile 名, archinstall 的 greeter 值, systemd 服务名, 追加包)
# greeter 必须是 archinstall GreeterType 的枚举值：GNOME 用 "gdm"（与
# archinstall GnomeProfile 默认一致），Xfce 用 "lightdm-gtk-greeter"（"lightdm"
# 会直接 ValueError），服务名才是 "lightdm"。
MAP = {
    "kde":   ("KDE Plasma", "sddm", "sddm",
              ["plasma-desktop", "sddm", "pipewire-pulse", "fcitx5-im",
               "fcitx5-chinese-addons", "noto-fonts-cjk", "wqy-microhei"]),
    "gnome": ("GNOME", "gdm", "gdm",
              ["gnome", "gdm", "pipewire-pulse", "fcitx5-im",
               "fcitx5-chinese-addons", "noto-fonts-cjk", "wqy-microhei"]),
    "xfce":  ("Xfce4", "lightdm-gtk-greeter", "lightdm",
              ["xfce4", "lightdm", "pipewire-pulse", "fcitx5-im",
               "fcitx5-chinese-addons", "noto-fonts-cjk", "wqy-microhei"]),
}
if choice not in MAP:
    print("desktop: none — 保持无桌面路径（profile_config 不动）", file=sys.stderr)
    sys.exit(0)

name, greeter, greeter_svc, add = MAP[choice]
c["profile_config"] = {
    "gfx_driver": GFX,
    "greeter": greeter,
    "profile": {"main": "Desktop", "details": [name]},
}
svc = [s for s in (c.get("services") or []) if isinstance(s, str)]
for need in (greeter_svc, "NetworkManager"):
    if need not in svc:
        svc.append(need)
c["services"] = svc
pk = [x for x in (c.get("packages") or []) if isinstance(x, str)]
for need in add:
    if need not in pk:
        pk.append(need)
c["packages"] = pk
json.dump(c, open(p, "w", encoding="utf-8"), ensure_ascii=False, indent=2)
print(f"desktop forced: {name} greeter={greeter} gfx_driver={GFX!r} services={svc} pkgs+={len(add)}", file=sys.stderr)
PY


cp "$CFG_TMP" "$OUT"
# 封口：评审看的是这份，写盘读的也是这份；中间被改就拒装（见 validate.py 注释）
python3 "$HERE/validate.py" --seal "$OUT" >/dev/null 2>&1 || die "cannot seal $OUT"
cp "$HW" "${OUT%.json}.hw.json" 2>/dev/null || true
say "配置已就绪：$OUT"
say "下一步：向导写入 creds.json，然后 archinstall --config … --creds … --dry-run"
