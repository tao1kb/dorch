#!/usr/bin/env python3
"""plan.sh 的包注入单测：按桌面路径注入，别一把梭。

直接跑 plan.sh 不现实（要 doubao 登录 + archinstall），所以这里把 plan.sh 里
那段内联 python（`<<'PY' … PY`）**原文抠出来**跑，而不是抄一份到测试里——
抄一份等于测了个假货，plan.sh 改了测试照样绿。

钉的口径（2026-12-23 qoderclicn 切换）：
  - qrencode / freetype2 / wqy-microhei：只有无桌面（lvgl 首启 + 二维码）才要
  - qoderclicn 是原生二进制：任何路径都不再注入 nodejs
  - vim：不是硬需求，不再出现在提示词与示例里
"""

import json
import os
import subprocess
import sys
import tempfile

R = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PLAN = os.path.join(R, "provider", "plan.sh")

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
        if "<<'PY'" in l and "cannot add packages" in l
    )
    end = next(i for i in range(start + 1, len(lines)) if lines[i].strip() == "PY")
    return "\n".join(lines[start + 1:end]) + "\n"


def run_injection(choice):
    """choice=None 表示桌面选择文件不存在。"""
    d = tempfile.mkdtemp(prefix="qorch-pkg-")
    cfg = os.path.join(d, "archinstall.json")
    json.dump({"packages": ["base", "linux", "linux-firmware", "sudo", "networkmanager"]},
              open(cfg, "w", encoding="utf-8"))
    choicefile = os.path.join(d, "desktop.choice")
    if choice is not None:
        open(choicefile, "w", encoding="utf-8").write(choice + "\n")
    r = subprocess.run([sys.executable, "-", cfg, choicefile],
                       input=extract_block(), text=True,
                       capture_output=True)
    if r.returncode != 0:
        print(r.stderr)
        raise SystemExit(f"注入块执行失败（choice={choice}）")
    return json.load(open(cfg, encoding="utf-8"))["packages"]


print("plan.sh 包注入")

src = open(PLAN, encoding="utf-8").read()

kde = run_injection("kde")
check("桌面路径不带 nodejs（qoderclicn 是原生二进制）", "nodejs" not in kde, kde)
check("桌面路径不带 qrencode（二维码只在无桌面 lvgl 路径）", "qrencode" not in kde, kde)
check("桌面路径不带 freetype2（lvgl 才需要）", "freetype2" not in kde, kde)
check("桌面路径不带 wqy-microhei（字体由桌面自己拉）", "wqy-microhei" not in kde, kde)
check("桌面路径不凭空加 vim", "vim" not in kde, kde)

none = run_injection("none")
check("无桌面路径不带 nodejs", "nodejs" not in none, none)
check("无桌面路径带 qrencode", "qrencode" in none, none)
check("无桌面路径带 freetype2", "freetype2" in none, none)
check("无桌面路径带 wqy-microhei", "wqy-microhei" in none, none)

missing = run_injection(None)
check("没写 desktop.choice → 按无桌面兜底（带 lvgl 依赖）",
      "qrencode" in missing and "freetype2" in missing and "wqy-microhei" in missing, missing)

weird = run_injection("kde\n")
check("choice 带行尾换行也能认成桌面路径",
      "qrencode" not in weird and "freetype2" not in weird, weird)

check("提示词不再把 vim 列为必须", "networkmanager、vim" not in src)
check("示例 packages 里没有 vim", '"sudo", "networkmanager", "vim"' not in src)
check("注入块读了 desktop.choice", "desktop.choice" in src)

print("plan.sh 包注入单测：" + ("全部通过" if fails == 0 else f"{fails} 条失败"))
sys.exit(1 if fails else 0)