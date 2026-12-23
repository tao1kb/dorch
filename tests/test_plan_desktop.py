#!/usr/bin/env python3
"""plan.sh 桌面注入块的单测：把内联 python 原文抠出来跑，不抄代码。

钉的口径（2026-12-23 XFCE 路径暴露的两个真洞）：
  - GFX 必须真的从 gfx.pick_gfx 算出来（以前只有 import，没有赋值，选桌面直接 NameError）
  - greeter 必须是 archinstall GreeterType 的枚举值：lightdm-gtk-greeter / sddm；
    services 里写的才是 systemd 服务名 lightdm / sddm
"""

import json
import os
import subprocess
import sys
import tempfile

R = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PLAN = os.path.join(R, "provider", "plan.sh")
HERE = os.path.join(R, "provider")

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
        if "<<'PY'" in l and "cannot apply desktop choice" in l
    )
    end = next(i for i in range(start + 1, len(lines)) if lines[i].strip() == "PY")
    return "\n".join(lines[start + 1:end]) + "\n"


def run_desktop(choice):
    d = tempfile.mkdtemp(prefix="qorch-desktop-")
    cfg = os.path.join(d, "archinstall.json")
    hw = os.path.join(d, "probe.json")
    base = {
        "packages": ["base", "linux", "linux-firmware", "sudo", "networkmanager"],
        "services": ["NetworkManager"],
        "profile_config": None,
    }
    json.dump(base, open(cfg, "w", encoding="utf-8"))
    json.dump({"gpus": [{"vendor": "Intel Corporation", "device": "AlderLake-S GT1"}]},
              open(hw, "w", encoding="utf-8"))
    r = subprocess.run([sys.executable, "-", cfg, choice, hw, HERE],
                       input=extract_block(), text=True, capture_output=True)
    if r.returncode != 0:
        print(r.stderr)
        raise SystemExit(f"桌面注入块执行失败（choice={choice}）")
    return json.load(open(cfg, encoding="utf-8")), r.stderr


print("plan.sh 桌面注入")

# archinstall 的枚举合法值，有装 archinstall 时顺手核对
try:
    sys.path.insert(0, "/usr/lib/python3.14/site-packages")
    from archinstall.default_profiles.profile import GreeterType
    from archinstall.lib.hardware import GfxDriver
except Exception:
    GreeterType = None
    GfxDriver = None

for choice, prof, greeter, svc, pkgs in [
    ("xfce", "Xfce4", "lightdm-gtk-greeter", "lightdm",
     ["xfce4", "lightdm", "pipewire-pulse", "fcitx5-im",
      "fcitx5-chinese-addons", "noto-fonts-cjk", "wqy-microhei"]),
    ("gnome", "GNOME", "lightdm-gtk-greeter", "lightdm",
     ["gnome", "lightdm", "pipewire-pulse", "fcitx5-im",
      "fcitx5-chinese-addons", "noto-fonts-cjk", "wqy-microhei"]),
    ("kde", "KDE Plasma", "sddm", "sddm",
     ["plasma-desktop", "sddm", "pipewire-pulse", "fcitx5-im",
      "fcitx5-chinese-addons", "noto-fonts-cjk", "wqy-microhei"]),
]:
    cfg, err = run_desktop(choice)
    pc = cfg.get("profile_config") or {}
    check(f"{choice}: profile={prof}", ((pc.get("profile") or {}).get("details") or []) == [prof], pc)
    check(f"{choice}: greeter={greeter}", pc.get("greeter") == greeter, pc.get("greeter"))
    check(f"{choice}: gfx_driver 已算出", pc.get("gfx_driver") == "All open-source", pc.get("gfx_driver"))
    check(f"{choice}: services 含 {svc} 且不含 greeter 包名",
          svc in (cfg.get("services") or [])
          and (greeter == svc or greeter not in (cfg.get("services") or [])),
          cfg.get("services"))
    check(f"{choice}: 追加包齐", all(p in (cfg.get("packages") or []) for p in pkgs),
          cfg.get("packages"))
    if GreeterType is not None:
        try:
            GreeterType(greeter)
            ok = True
        except Exception:
            ok = False
        check(f"{choice}: greeter 是 archinstall 合法枚举", ok, greeter)
    if GfxDriver is not None:
        try:
            GfxDriver(pc.get("gfx_driver"))
            ok = True
        except Exception:
            ok = False
        check(f"{choice}: gfx_driver 是 archinstall 合法枚举", ok, pc.get("gfx_driver"))
    check(f"{choice}: 日志不泄凭据/授权链接", "sk-" not in err and "machine_token" not in err, err)

cfg, _ = run_desktop("none")
check("none: profile_config 保持不动", cfg.get("profile_config") is None, cfg.get("profile_config"))
check("none: 不塞桌面服务", (cfg.get("services") or []) == ["NetworkManager"], cfg.get("services"))
check("none: 不塞桌面包", all(p in ("base", "linux", "linux-firmware", "sudo", "networkmanager")
                              for p in cfg.get("packages") or []), cfg.get("packages"))

print("plan.sh 桌面注入单测：" + ("全部通过" if fails == 0 else f"{fails} 条失败"))
sys.exit(1 if fails else 0)
