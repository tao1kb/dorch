"""dorch · 显卡档位选择（archinstall 的 profile_config.gfx_driver）。

单独成文件，只为一件事：**能单测**。这段逻辑决定装完是 mesa 全家桶还是
nvidia-open，改坏了的症状是"装完黑屏/没硬件加速"，只能靠真机发现——所以把它
从 plan.sh 的 heredoc 里搬出来，让 tests/test_gfx.py 在 CI 里就能钉住行为。

收口口径（评审 2026-12-23）：只有"整机纯 NVIDIA 一块显示设备"才切。
AMD / Intel 一律留在 All open-source —— 切到 AmdOpenSource / IntelOpenSource
是**减配**，不是优化。
"""

import json
import re
import sys

ALL_OPEN = "All open-source"
NVIDIA_OPEN = "Nvidia (open kernel module for newer GPUs, Turing+)"
NVIDIA_NOUVEAU = "Nvidia (open-source nouveau driver)"


def pick_gfx(path):
    """按 probe.json 的 GPU 选 archinstall 4.5 的 gfx_driver 合法值。

    取值与包映射以本机 archinstall 4.5-1 的 lib/hardware.py 为准：
    All open-source 已含 mesa + xf86-video-amdgpu/ati/nouveau + libva-intel-driver
    + intel-media-driver + vpl-gpu-rt + libvpl + vulkan-radeon/intel/nouveau（11 包），
    所以 AMD / Intel 机器不需要切到 AmdOpenSource(4 包) / IntelOpenSource(6 包)
    ——那两个反而更少，切过去是减配。

    只有 NVIDIA 有实质差别：NvidiaOpenKernel 只装 nvidia-open-dkms + dkms +
    libva-nvidia-driver，不含 mesa。因此仅当整机只有 NVIDIA 一块显示设备时才切；
    混合显卡（核显 + N 卡）保留 All open-source，免得核显失去 mesa。
    代号认不出时走 nouveau（全开源），不赌专有内核模块——装错比没装更糟。

    厂商名用词边界匹配：lspci 的 "INTEL CORPORATION" 里含子串 "ATI"
    （CORPOR-ATI-ON），裸 in 判断会把 Intel 误判成 AMD。
    """
    try:
        hw = json.load(open(path, encoding="utf-8"))
    except Exception as e:
        print(f"gfx: 读 probe 失败({e})，回退 {ALL_OPEN}", file=sys.stderr)
        return ALL_OPEN
    gpus = [g for g in (hw.get("gpus") or []) if isinstance(g, dict)]
    tags = [f'{g.get("vendor", "")} {g.get("device", "")}'.upper() for g in gpus]
    if not tags:
        print(f"gfx: 探针无 GPU，回退 {ALL_OPEN}", file=sys.stderr)
        return ALL_OPEN

    vend = set()
    for t in tags:
        if re.search(r"\bNVIDIA\b", t):
            vend.add("nvidia")
        elif re.search(r"\b(?:AMD|ATI)\b", t):
            vend.add("amd")
        elif re.search(r"\bINTEL\b", t):
            vend.add("intel")
        else:
            vend.add("other")
    print(f"gfx: vendors={sorted(vend)} lspci={tags}", file=sys.stderr)

    if vend != {"nvidia"}:
        return ALL_OPEN   # 无 N 卡，或混合显卡：保留 mesa 给核显

    dev = " ".join(tags)
    # TU=Turing GA=Ampere AD=Ada GB=Blackwell → nvidia-open 内核模块支持
    if re.search(r"\b(?:TU|GA|AD|GB)\d{2,3}", dev):
        return NVIDIA_OPEN
    # GK/GM/GP/GV（Kepler~Volta）或认不出代号 → 开源 nouveau
    return NVIDIA_NOUVEAU