#!/bin/bash
# 确认页摘要 + qodercn 复用到目标机 的契约单测：
#   - review 页按 Enter 前必须给出中文方案摘要（6 行内、78 半角宽内），并写进 ui-check
#   - qoderclicn 二进制 + 登录配置随安装搬到目标用户 arch，qodercn/qodercn-web 立即可用
#   - 登录配置只搬进目标家目录（700、go-rwx），不能写进日志或 Ventoy 盘
set -u
R="$(cd "$(dirname "$0")/.." && pwd)"
WIZ="$R/profile/airootfs/usr/local/bin/qorch-wizard"
UI="$R/ui/main.c"
PULL="$R/payload/ventoy/pull-engines.sh"
WEB="$R/payload/target/qodercn-web"
MK="$R/scripts/make-ventoy-payload.sh"
pass=0; fail=0
ck() { pass=$((pass+1)); }
ng() { fail=$((fail+1)); echo "失败: $*"; }

T=$(mktemp -d /tmp/qorch-review.XXXXXX)
trap 'rm -rf "$T"' EXIT

echo "确认页摘要与 qodercn 复用"

# --- 1) 摘要生成器：从向导里抠出 stage_review 的 python 块实际跑 ---
python3 - "$WIZ" "$T/review.py" <<'PY'
import sys
src = open(sys.argv[1], encoding="utf-8").read()
marker = 'python3 - "$RUN/archinstall.json" "$RUN/review-cn.txt"'
start = src.index(marker)
a = src.index("<<'PY'\n", start) + len("<<'PY'\n")
b = src.index("\nPY\n", a)
open(sys.argv[2], "w", encoding="utf-8").write(src[a:b] + "\n")
PY
[ -s "$T/review.py" ] && ck || ng "未抠出 review 摘要生成器"

python3 - "$T/cfg.json" <<'PY'
import json, sys
pk = ["base", "linux", "linux-firmware", "networkmanager", "sudo", "vim",
      "xfce4", "xfce4-goodies", "lightdm", "lightdm-gtk-greeter",
      "pipewire-pulse", "fcitx5", "fcitx5-gtk", "fcitx5-configtool",
      "fcitx5-chinese-addons", "noto-fonts-cjk", "wqy-microhei", "git", "curl"]
cfg = {
    "hostname": "qorchbox",
    "timezone": "Asia/Shanghai",
    "packages": pk,
    "machine_token": "LEAKME",
    "bootloader_config": {"bootloader": "Systemd-boot"},
    "locale_config": {"sys_lang": "zh_CN", "sys_enc": "UTF-8"},
    "profile_config": {
        "profile": {"details": ["Xfce4"]},
        "greeter": "lightdm-gtk-greeter",
    },
    "disk_config": {
        "device_modifications": [{
            "device": "/dev/vdb",
            "partitions": [
                {
                    "mountpoint": "/boot", "fs_type": "fat32",
                    "size": {"value": 512, "unit": "MiB"},
                    "flags": ["esp"], "btrfs": [],
                },
                {
                    "mountpoint": "/", "fs_type": "btrfs",
                    "size": {"value": 0, "unit": "B"},
                    "flags": [], "btrfs": [
                        {"name": "@", "mountpoint": "/"},
                        {"name": "@home", "mountpoint": "/home"},
                    ],
                },
            ],
        }],
    },
}
json.dump(cfg, open(sys.argv[1], "w", encoding="utf-8"), ensure_ascii=False)
PY

python3 - "$T/probe.json" <<'PY'
import json, sys
json.dump({"disks": [{"device": "/dev/vdb", "sizeGiB": 40, "model": "QEMU HARDDISK"}]},
          open(sys.argv[1], "w", encoding="utf-8"))
PY
python3 "$T/review.py" "$T/cfg.json" "$T/cn.txt" "$T/probe.json" >/dev/null && ck || ng "review 摘要生成器运行失败"
python3 - "$T/cn.txt" <<'PY' && ck || ng "review 摘要内容/宽度/行数不合契约"
import sys, unicodedata
txt = open(sys.argv[1], encoding="utf-8").read()
lines = [l for l in txt.splitlines() if l]
def wide(s):
    return sum(2 if unicodedata.east_asian_width(c) in ("W", "F") else 1 for c in s)
assert 4 <= len(lines) <= 6, f"行数={len(lines)}"
assert all(wide(l) <= 78 for l in lines), [wide(l) for l in lines]
assert len(lines) == 5, lines
assert lines[0] == "磁盘　将使用这块 40G 的磁盘安装系统，原有数据会清空，并自动配好开机引导"
assert lines[1] == "分区　512M 启动分区 + 约 39.5G 系统分区（支持快照）"
assert lines[2] == "桌面　XFCE 轻量桌面 · 图形登录 · 中文输入法 · 系统语言：简体中文"
assert lines[3] == "系统　电脑名 qorchbox · 时区 上海 · 账号 arch（下一步设密码）"
assert lines[4] == "软件包　共 19 个（基础系统、网络、桌面、中文环境）"
for raw in ("/dev/vdb", "Systemd-boot", "/boot", "fat32", "btrfs", "MiB", "ESP",
            "@home", "lightdm", "fcitx5", "zh_CN", "Asia/Shanghai", "base", "xfce4"):
    assert raw not in txt, (raw, txt)
assert "LEAKME" not in txt and "machine_token" not in txt
PY

# 超长包列表：仍压缩成单行总数，不逐个铺开
python3 - "$T/cfg_long.json" <<'PY'
import json, sys
pk = ["very-long-package-name-number-%02d" % i for i in range(30)]
json.dump({
    "hostname": "long-host-name-example",
    "timezone": "America/Argentina/Buenos_Aires",
    "packages": pk,
    "bootloader_config": {"bootloader": "GRUB"},
    "locale_config": {"sys_lang": "zh_CN", "sys_enc": "UTF-8"},
    "profile_config": {"profile": {"details": ["Plasma"]}, "greeter": "sddm"},
    "disk_config": {"device_modifications": [{
        "device": "/dev/nvme0n1",
        "partitions": [{
            "mountpoint": "/", "fs_type": "ext4",
            "size": {"value": 0, "unit": "B"}, "flags": [], "btrfs": [],
        }],
    }]},
}, open(sys.argv[1], "w", encoding="utf-8"), ensure_ascii=False)
PY
python3 "$T/review.py" "$T/cfg_long.json" "$T/cn_long.txt" >/dev/null && ck || ng "超长配置摘要生成失败"
python3 - "$T/cn_long.txt" <<'PY' && ck || ng "超长配置摘要超行数/超宽/缺总数"
import sys, unicodedata
lines = [l for l in open(sys.argv[1], encoding="utf-8").read().splitlines() if l]
def wide(s):
    return sum(2 if unicodedata.east_asian_width(c) in ("W", "F") else 1 for c in s)
assert len(lines) == 5, lines
assert all(wide(l) <= 78 for l in lines), [wide(l) for l in lines]
assert lines[0] == "磁盘　将使用这块目标磁盘安装系统，原有数据会清空，并自动配好开机引导"
assert lines[1] == "分区　剩余空间 系统分区"
assert "桌面　KDE 桌面 · 图形登录 · 系统语言：简体中文" in lines[2]
assert "Buenos Aires" in lines[3]
assert lines[-1] == "软件包　共 30 个", lines[-1]
assert not any("very-long-package-name" in l for l in lines), lines
PY

# --- 2) 向导/UI 接线：摘要进 ui-check；UI 支持 6 行 ---
grep -qF 'while IFS= read -r l; do [ -n "$l" ] && rv+=("$l"); done < "$RUN/review-cn.txt"' "$WIZ" \
  && ck || ng "stage_review 未把中文摘要读进 rv"
grep -qF 'ui_check "${rv[@]}"' "$WIZ" && ck || ng "stage_review 未把摘要交给 ui_check"
grep -qF 'ui_list "确认这份方案"' "$WIZ" && ck || ng "确认页 ui_list 丢失"
grep -qF '确认后会清空这块磁盘，按此方案安装' "$WIZ" \
  && ! grep -qF '确认后会清空 $TARGET' "$WIZ" && ck || ng "确认页副标题仍暴露设备路径"
grep -qF 'char chk[6][256]' "$UI" && grep -qF 'nc < 6' "$UI" && ck || ng "UI 复核清单未扩到 6 行"
grep -qF 'chk_gap' "$UI" && grep -qF 'label_w(scr, chk[i]' "$UI" && ck || ng "UI 复核清单未按 6 行收紧/绘制"

# --- 3) 目标机复用：二进制、命令名、登录配置、网页入口、桌面入口 ---
grep -q 'need_run "qodercn-link" ln -sfn qoderclicn "$ROOTM"/usr/local/bin/qodercn' "$WIZ" \
  && ck || ng "目标机缺少 qodercn 命令名"
grep -q 'need_run "qorch-cli-link" ln -sfn qoderclicn "$ROOTM"/usr/local/bin/qorch-cli' "$WIZ" \
  && ck || ng "目标机缺少 qorch-cli 命令名"
grep -q 'need_run "qodercn-web" install -Dm755 "$PV"/qodercn-web "$ROOTM"/usr/local/bin/qodercn-web' "$WIZ" \
  && ck || ng "目标机未安装 qodercn-web"
grep -q 'usr/local/bin/qodercn-web' "$WIZ" && ck || ng "收尾探针缺 qodercn-web"

grep -q 'QCFG_DST="$ROOTM$USERH/.qoder-cn"' "$WIZ" && ck || ng "未定义目标 qoder 配置目录"
grep -qF 'if [ -s "$QCFG_SRC/.auth/user" ]' "$WIZ" && ck || ng "未先确认 live 登录存在"
grep -q 'need_run "qoder-config" cp -a "$QCFG_SRC"/. "$QCFG_DST"/' "$WIZ" \
  && ck || ng "未把登录配置搬进目标家目录"
grep -q 'need_file "qoder-auth" "$QCFG_DST/.auth/user"' "$WIZ" \
  && ck || ng "未核对搬过去的 .auth/user"
grep -q 'rm -rf "$QCFG_DST/tmp" "$QCFG_DST/logs" "$QCFG_DST/.auth/.credential-transaction"' "$WIZ" \
  && ck || ng "未清掉 tmp/logs/凭据事务锁"
grep -q 'chmod -R go-rwx "$QCFG_DST"' "$WIZ" && ck || ng "目标登录配置未收紧权限"
grep -q 'no live qoderclicn config to carry' "$WIZ" && ck || ng "缺登录时没有显式告警"
bad=$(grep -n 'machine_token' "$WIZ" | grep -v 'grep -viE' || true)
[ -z "$bad" ] && ck || ng "向导源码在脱敏过滤器之外出现 machine_token：$bad"
grep -q 'machine_token' "$WEB" && ng "qodercn-web 里出现 machine_token" || ck

# --- 3b) qoderclicn 默认中文：live 配置、目标机合并、首启兜底 ---
grep -qF '{"ui":{"language":"zh-CN"}}' "$R/payload/ventoy/boot.sh" \
  && grep -qF '/run/qoder-cn/settings.json' "$R/payload/ventoy/boot.sh" \
  && ck || ng "live 未写 qoderclicn 默认中文 settings.json"
grep -qF '{"ui":{"language":"zh-CN"}}' "$R/payload/target/firstboot-login" \
  && grep -qF 'ensure_qoder_settings' "$R/payload/target/firstboot-login" \
  && ck || ng "目标机首启未兜底写 qoderclicn 默认中文"
grep -qF 'if not ui.get("language")' "$WIZ" && grep -qF 'ui["language"] = "zh-CN"' "$WIZ" \
  && grep -qF 'need_file "qoder-settings" "$QCFG_DST/settings.json"' "$WIZ" \
  && ck || ng "向导未合并写入目标 qoderclicn 默认中文"
python3 - "$WIZ" "$T/qset.py" <<'PY'
import sys
src = open(sys.argv[1], encoding="utf-8").read()
marker = 'python3 - "$QCFG_DST/settings.json"'
start = src.index(marker)
op = src.index("<<'PY'", start)
a = src.index("\n", op) + 1
b = src.index("\nPY\n", a)
open(sys.argv[2], "w", encoding="utf-8").write(src[a:b] + "\n")
PY
[ -s "$T/qset.py" ] && ck || ng "未抠出 qoder settings 合并器"
printf '{"general":{"enableAutoUpdate":false},"ui":{"showHomeDirectoryWarning":false}}\n' \
  > "$T/settings.json"
python3 "$T/qset.py" "$T/settings.json" && ck || ng "qoder settings 合并器运行失败"
python3 - "$T/settings.json" <<'PY' && ck || ng "qoder settings 合并结果不合契约"
import json, os, sys
p = sys.argv[1]
d = json.load(open(p, encoding="utf-8"))
assert d["ui"]["language"] == "zh-CN", d
assert d["ui"]["showHomeDirectoryWarning"] is False, d
assert d["general"]["enableAutoUpdate"] is False, d
assert (os.stat(p).st_mode & 0o777) == 0o600, oct(os.stat(p).st_mode)
PY
printf '{"ui":{"language":"en"}}\n' > "$T/settings-en.json"
python3 "$T/qset.py" "$T/settings-en.json"
python3 - "$T/settings-en.json" <<'PY' && ck || ng "qoder settings 覆盖了用户显式语言"
import json, sys
d = json.load(open(sys.argv[1], encoding="utf-8"))
assert d["ui"]["language"] == "en", d
PY

grep -q 'Exec=/usr/local/bin/qodercn$' "$WIZ" && grep -q 'Exec=/usr/local/bin/qodercn-web$' "$WIZ" && ck \
  || ng "桌面入口缺少 Qoder CLI / Web"
grep -qF '$ROOTM$USERH/.local/share/applications' "$WIZ" && grep -qF '$ROOTM$USERH/Desktop' "$WIZ" \
  && ck || ng "桌面入口未安装到菜单与桌面"
grep -q 'need_file "qodercn-desktop"' "$WIZ" && grep -q 'need_file "qodercn-web-desktop"' "$WIZ" \
  && ck || ng "桌面入口缺少产物核对"
grep -q 'https://qoder.cn/agents' "$WIZ" && grep -q 'qodercn-web' "$WIZ" && ck \
  || ng "机器说明未写 qodercn-web 用法"

# --- 4) qodercn-web 脚本 & payload 打包 ---
[ -x "$WEB" ] && ck || ng "payload/target/qodercn-web 不存在或不可执行"
grep -q '/usr/local/bin/qodercn remote-control --directory "$HOME"' "$WEB" \
  && ck || ng "qodercn-web 未调用 qodercn remote-control"
grep -q 'install -m 755 "$ROOT"/payload/target/qodercn-web "$DST"/qodercn-web' "$MK" \
  && ck || ng "make-ventoy-payload 未安装 qodercn-web"
grep -q '"$DST"/qodercn-web' "$MK" && ck || ng "make-ventoy-payload 的 mcopy 列表缺 qodercn-web"
[ -x "$R/payload/ventoy/QORCH/qodercn-web" ] && ck || ng "生成后的 payload 缺可执行的 qodercn-web"

# --- 5) 缓存：只缓存二进制包，不缓存配置 ---
grep -q 'CACHE_TGZ=' "$PULL" && grep -q 'QODER_SHA' "$PULL" && ck || ng "缓存路径未绑定版本/sha256"
grep -q 'QORCH_CACHE_DIR' "$PULL" && ck || ng "缓存目录不可覆盖（测试/取证不便）"

printf '确认页摘要与 qodercn 复用单测：%d 通过，%d 失败\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
