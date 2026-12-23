#!/usr/bin/env python3
"""gfx.py 的单测：钉住"只有整机纯 NVIDIA 才切"这条口径。

为什么值得单独测：这段选错，装完就是黑屏或没有硬件加速，只能在真机上发现。
评审（2026-12-23）也点名 AMD/Intel 分支是减配——所以这里既测"该切的切"，
也测"不该切的绝不切"。
"""

import json
import os
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "provider"))

import gfx  # noqa: E402

fails = 0


def check(name, got, want):
    global fails
    if got == want:
        print(f"  ok   {name}")
    else:
        fails += 1
        print(f"  FAIL {name}: got={got!r} want={want!r}")


def probe(gpus):
    f = tempfile.NamedTemporaryFile("w", suffix=".json", delete=False, encoding="utf-8")
    json.dump({"gpus": gpus}, f)
    f.close()
    return f.name


INTEL = {"vendor": "Intel Corporation", "device": "Alder Lake-P GT2 [Iris Xe Graphics]"}
AMD = {"vendor": "Advanced Micro Devices, Inc. [AMD/ATI]", "device": "Navi 23 [Radeon RX 6600]"}
NV_TU = {"vendor": "NVIDIA Corporation", "device": "TU117M [GeForce GTX 1650 Mobile]"}
NV_GA = {"vendor": "NVIDIA Corporation", "device": "GA104 [GeForce RTX 3070]"}
NV_GK = {"vendor": "NVIDIA Corporation", "device": "GK104 [GeForce GTX 770]"}
NV_GB = {"vendor": "NVIDIA Corporation", "device": "GB202 [GeForce RTX 5090]"}

print("gfx.pick_gfx")
check("读不到 probe 文件 → All open-source", gfx.pick_gfx("/nonexistent/probe.json"), gfx.ALL_OPEN)
check("probe 里没有 GPU → All open-source", gfx.pick_gfx(probe([])), gfx.ALL_OPEN)
check("纯 Intel（vendor 里含 CORPOR-ATI-ON）→ All open-source", gfx.pick_gfx(probe([INTEL])), gfx.ALL_OPEN)
check("纯 AMD → All open-source（不切 AmdOpenSource，那是减配）", gfx.pick_gfx(probe([AMD])), gfx.ALL_OPEN)
check("Intel + AMD → All open-source", gfx.pick_gfx(probe([INTEL, AMD])), gfx.ALL_OPEN)
check("纯 NVIDIA Turing → nvidia-open", gfx.pick_gfx(probe([NV_TU])), gfx.NVIDIA_OPEN)
check("纯 NVIDIA Ampere → nvidia-open", gfx.pick_gfx(probe([NV_GA])), gfx.NVIDIA_OPEN)
check("纯 NVIDIA Blackwell → nvidia-open", gfx.pick_gfx(probe([NV_GB])), gfx.NVIDIA_OPEN)
check("纯 NVIDIA Kepler → nouveau", gfx.pick_gfx(probe([NV_GK])), gfx.NVIDIA_NOUVEAU)
check("核显 + N 卡（混合）→ All open-source", gfx.pick_gfx(probe([INTEL, NV_GA])), gfx.ALL_OPEN)
check(
    "不认识的厂商 → All open-source",
    gfx.pick_gfx(probe([{"vendor": "VMware", "device": "SVGA II Adapter"}])),
    gfx.ALL_OPEN,
)

# 三个合法值是 archinstall 4.5 的枚举原文，拼错一个 dry-run 就过不去
for v in (gfx.ALL_OPEN, gfx.NVIDIA_OPEN, gfx.NVIDIA_NOUVEAU):
    check(f"取值是 archinstall 枚举原文：{v}", v in (
        "All open-source",
        "Nvidia (open kernel module for newer GPUs, Turing+)",
        "Nvidia (open-source nouveau driver)",
    ), True)

print("gfx 单测：" + ("全部通过" if fails == 0 else f"{fails} 条失败"))
sys.exit(1 if fails else 0)