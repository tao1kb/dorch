#!/usr/bin/env bash
# qorch · 硬件探针
# 输出一份稳定的 JSON 快照：磁盘、固件、CPU/内存、GPU、网络、工具版本。
# 只读，不挂载、不写盘。plan.sh 用它作为模型的唯一事实来源。
set -euo pipefail

exec python3 - "$@" <<'PY'
import json, os, re, subprocess, sys, time

def sh(cmd, default=""):
    try:
        return subprocess.run(cmd, shell=True, capture_output=True, text=True,
                              timeout=20).stdout.strip()
    except Exception:
        return default

def lsblk():
    out = sh("lsblk -J -b -o NAME,MODEL,SERIAL,SIZE,TRAN,TYPE,ROTA,FSTYPE,LABEL,MOUNTPOINT,PARTUUID")
    try:
        return json.loads(out or "{}").get("blockdevices", [])
    except Exception:
        return []

def mounts():
    pairs = []
    try:
        with open("/proc/mounts") as f:
            for line in f:
                p = line.split()
                if len(p) >= 2:
                    pairs.append((p[0], p[1]))
    except Exception:
        pass
    return pairs

def firmware():
    efi = os.path.exists("/sys/firmware/efi")
    sb = None
    for name in os.listdir("/sys/firmware/efi/efivars") if efi else []:
        if name.startswith("SecureBoot-"):
            try:
                with open(os.path.join("/sys/firmware/efi/efivars", name), "rb") as f:
                    sb = bool(f.read()[4] & 0x01)
            except Exception:
                pass
            break
    return {"mode": "uefi" if efi else "bios", "secureBoot": sb}

def cpu():
    model, threads = "", 0
    try:
        with open("/proc/cpuinfo") as f:
            for line in f:
                if line.startswith("model name") and not model:
                    model = line.split(":", 1)[1].strip()
                elif line.startswith("processor"):
                    threads += 1
    except Exception:
        pass
    return {"model": model, "threads": threads}

def mem_mib():
    try:
        with open("/proc/meminfo") as f:
            for line in f:
                if line.startswith("MemTotal:"):
                    return int(line.split()[1]) // 1024
    except Exception:
        pass
    return 0

def gpus():
    # lspci -mm 形如：01:00.0 "VGA compatible controller" "NVIDIA Corporation" "TU106M [...]" -r a1 "子系统厂商"
    res = []
    for line in (sh("lspci -mm") or "").splitlines():
        qu = re.findall(r'"([^"]*)"', line)
        if not qu:
            continue
        if not re.match(r"^(VGA compatible controller|3D controller|Display controller)$", qu[0]):
            continue
        res.append({
            "slot": line.split()[0],
            "class": qu[0],
            "vendor": qu[1] if len(qu) > 1 else "",
            "device": qu[2] if len(qu) > 2 else "",
        })
    return res

def disks():
    mp = mounts()
    mounted_devs = {d for d, _ in mp}
    out = []
    for d in lsblk():
        if d.get("type") != "disk":
            continue
        name = d.get("name", "")
        # 排除内存盘、回环、光驱、空读卡器：它们不是安装目标
        if re.match(r"^(zram|loop|ram|sr)", name):
            continue
        if int(d.get("size") or 0) < 1 * 1024**3:
            continue
        size = int(d.get("size") or 0)
        parts = []
        busy = False
        for c in d.get("children") or []:
            psize = int(c.get("size") or 0)
            dev = "/dev/" + c.get("name", "")
            part_mounts = [m for dd, m in mp if dd == dev]
            if part_mounts:
                busy = True
            parts.append({
                "device": dev,
                "sizeGiB": round(psize / 1024**3, 1),
                "fs": c.get("fstype") or "",
                "label": c.get("label") or "",
                "mountpoints": part_mounts,
            })
        out.append({
            "device": "/dev/" + d.get("name", ""),
            "model": (d.get("model") or "").strip(),
            "serial": (d.get("serial") or "").strip(),
            "sizeBytes": size,
            "sizeGiB": round(size / 1024**3, 1),
            "tran": d.get("tran") or "",
            "rotational": str(d.get("rota")) == "1",
            "mounted": busy or ("/dev/" + d.get("name", "")) in mounted_devs,
            "partitions": parts,
        })
    out.sort(key=lambda x: x["device"])
    return out

def network():
    res = []
    base = "/sys/class/net"
    for ifname in sorted(os.listdir(base)) if os.path.isdir(base) else []:
        if ifname == "lo":
            continue
        ifp = os.path.join(base, ifname)
        try:
            with open(os.path.join(ifp, "operstate")) as f:
                state = f.read().strip()
        except Exception:
            state = "unknown"
        res.append({
            "ifname": ifname,
            "state": state,
            "wireless": os.path.exists(os.path.join(ifp, "wireless")),
        })
    return res

def tools():
    return {
        "archinstall": sh("pacman -Q archinstall 2>/dev/null").replace("archinstall ", ""),
        "qianwen": sh("/run/qorch/engines/qianwen/node_modules/.bin/qianwen version 2>/dev/null | head -1"),
        "kernel": os.uname().release,
    }

snapshot = {
    "generatedAt": time.strftime("%Y-%m-%dT%H:%M:%S%z"),
    "iso": "qorch",
    "firmware": firmware(),
    "cpu": cpu(),
    "memoryMiB": mem_mib(),
    "gpus": gpus(),
    "disks": disks(),
    "network": network(),
    "tools": tools(),
    "warnings": [],
}

if snapshot["firmware"]["mode"] != "uefi":
    snapshot["warnings"].append("非 UEFI 启动：本版只支持 UEFI + systemd-boot")
if not any(d["state"] == "up" and not d["wireless"] for d in snapshot["network"]):
    snapshot["warnings"].append("没有已连接的有线网络")
if not any(d["sizeGiB"] >= 20 for d in snapshot["disks"]):
    snapshot["warnings"].append("没有容量 >= 20GiB 的磁盘")

print(json.dumps(snapshot, ensure_ascii=False, indent=2, sort_keys=True))
PY
