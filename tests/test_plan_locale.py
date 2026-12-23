#!/usr/bin/env python3
"""plan.sh locale 契约单测：目标系统语言固定简体中文。

直接跑 plan.sh 不现实（要 qoderclicn 登录 + archinstall），所以把内联的
机械字段补全块原文抠出来跑，验证模型即使写回 en_US 也会被改成 zh_CN/UTF-8。
"""

import json
import os
import subprocess
import sys
import tempfile

R = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PLAN = os.path.join(R, "provider", "plan.sh")
WIZ = os.path.join(R, "profile", "airootfs", "usr", "local", "bin", "qorch-wizard")

fails = 0


def check(name, cond, detail=""):
    global fails
    if cond:
        print(f"  ok   {name}")
    else:
        fails += 1
        print(f"  FAIL {name} {detail}")


def extract_block():
    lines = open(PLAN, encoding="utf-8").read().splitlines()
    start = next(
        i for i, l in enumerate(lines)
        if "<<'PY'" in l and '"$CFG_TMP" "$ESPSIZE" "$HW" "$DISK"' in l
    )
    end = next(i for i in range(start + 1, len(lines)) if lines[i].strip() == "PY")
    return "\n".join(lines[start + 1:end]) + "\n"


def run_normalize(locale_config):
    d = tempfile.mkdtemp(prefix="qorch-locale-")
    cfg = os.path.join(d, "archinstall.json")
    hw = os.path.join(d, "probe.json")
    base = {
        "packages": ["base", "linux", "linux-firmware", "sudo", "networkmanager"],
        "disk_config": {
            "config_type": "manual_partitioning",
            "device_modifications": [{
                "device": "/dev/vda",
                "wipe": True,
                "partitions": [
                    {"length": 512, "unit": "MiB", "fs_type": "fat32",
                     "mountpoint": "/boot", "flags": ["boot"]},
                    {"length": "rest", "unit": "MiB", "fs_type": "btrfs",
                     "mountpoint": "/", "btrfs": []},
                ],
            }],
        },
    }
    if locale_config is not None:
        base["locale_config"] = locale_config
    json.dump(base, open(cfg, "w", encoding="utf-8"))
    json.dump({"disks": [{"device": "/dev/vda", "sizeGiB": 40}]},
              open(hw, "w", encoding="utf-8"))
    r = subprocess.run([sys.executable, "-", cfg, "512", hw, "/dev/vda"],
                       input=extract_block(), text=True, capture_output=True)
    if r.returncode != 0:
        print(r.stderr)
        raise SystemExit("plan.sh 机械字段补全块执行失败")
    return json.load(open(cfg, encoding="utf-8"))


print("plan.sh locale 注入")

src = open(PLAN, encoding="utf-8").read()
check("提示词要求 sys_lang=zh_CN", "sys_lang 用 zh_CN、sys_enc 用 UTF-8" in src)
check("示例 JSON 使用 zh_CN", '"locale_config": {"sys_lang": "zh_CN"' in src)
check("示例 JSON 不再出现 en_US", '"sys_lang": "en_US"' not in src)

cfg = run_normalize({"sys_lang": "en_US", "sys_enc": "UTF-8", "kb_layout": "fr"})
loc = cfg.get("locale_config") or {}
check("模型写 en_US 会被改成 zh_CN", loc.get("sys_lang") == "zh_CN", loc)
check("sys_enc 固定 UTF-8", loc.get("sys_enc") == "UTF-8", loc)
check("保留已有 kb_layout", loc.get("kb_layout") == "fr", loc)

cfg = run_normalize(None)
loc = cfg.get("locale_config") or {}
check("缺 locale_config 时补成 zh_CN.UTF-8", loc.get("sys_lang") == "zh_CN"
      and loc.get("sys_enc") == "UTF-8", loc)
check("缺 kb_layout 时默认 us", loc.get("kb_layout") == "us", loc)

wiz = open(WIZ, encoding="utf-8").read()
check("stage_bundle 写目标 locale.conf 为 zh_CN.UTF-8",
      "printf 'LANG=zh_CN.UTF-8\\n' > \"$ROOTM\"/etc/locale.conf" in wiz)

print("plan.sh locale 注入单测：" + ("全部通过" if fails == 0 else f"{fails} 条失败"))
sys.exit(1 if fails else 0)
