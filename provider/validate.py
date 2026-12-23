#!/usr/bin/env python3
"""dorch · archinstall 配置安全门禁

职责只有一个：**在写盘之前，确认这份配置不会毁掉不该毁的东西**。
不判断"这套布局好不好"——那是人的事；只判断"这套布局是否自相矛盾或危险"。

设计原则（审计 2026-12-19）：
  - fail-closed：任何拿不准的情况一律 FAIL，不放行。
  - 事实只从 probe.json 来：设备存在性、容量、挂载状态都现场核对，
    不相信配置里的自称。
  - 每条检查给独立结论，人能看懂是哪一条挡住的。

用法：
    validate.py <archinstall.json> --hw <probe.json>   校验
    validate.py <archinstall.json> --seal              写封口侧车 .sha256
    validate.py <archinstall.json> --verify-seal       复核封口（不一致返回 1）
退出码：0 通过；1 有 FAIL 或封口不符；2 用法错误。
"""
from __future__ import annotations

import argparse
import hashlib
import json
import re
import sys

# 挂载点白名单：archinstall 允许任意路径，但我们只接受这套布局
ALLOWED_MOUNTS = {"/", "/boot", "/home", "/var/log", "/var/cache/pacman/pkg", "/.snapshots"}
ALLOWED_FS = {"fat32", "btrfs", "ext4", "xfs"}
# 包名：官方仓库的合法字符集。任何空白、分号、管道、$ 都在这里被挡掉
PKG_RE = re.compile(r"^[a-z0-9][a-z0-9@._+-]*$")
# 一旦在配置里出现这些键，说明模型越界写了凭据
CRED_KEYS = {"users", "root_enc_password", "!root-password", "!users", "enc_password"}


class Result:
    def __init__(self) -> None:
        self.items: list[tuple[str, str, str]] = []  # (status, name, detail)

    def ok(self, name: str, detail: str = "") -> None:
        self.items.append(("PASS", name, detail))

    def fail(self, name: str, detail: str) -> None:
        self.items.append(("FAIL", name, detail))

    def warn(self, name: str, detail: str) -> None:
        self.items.append(("WARN", name, detail))

    @property
    def failed(self) -> bool:
        return any(s == "FAIL" for s, _, _ in self.items)

    def dump(self) -> None:
        for status, name, detail in self.items:
            line = f"  [{status:4}] {name}"
            if detail:
                line += f" — {detail}"
            print(line)


def gib(mib: float) -> float:
    return round(mib / 1024, 1)


# ---------------------------------------------------------------- 配置封口
# 旧版给 plan.json 算 manifestHash，挡住"模型出完计划、评审完、写盘前又被改"。
# 治理那轮把 plan.json 这层删了（模型直出 archinstall 配置），哈希跟着没了 ——
# 但**要保护的东西还在**：人看的是 review.txt 那份内容，archinstall 读的是
# 同一个文件，中间隔着"账号密码"和"dry-run"两步，文件完全可能被换掉。
#
# 所以不是恢复旧函数（旧函数哈希的是已经不存在的 plan 结构），而是把封口
# 挪到新载体上：对 archinstall 配置的语义内容哈希（键序/缩进不影响），
# 生成时写 .sha256 侧车，写盘前复核，不一致就拒装 —— fail-closed。
SEAL_SUFFIX = ".sha256"


def config_hash(cfg: dict) -> str:
    blob = json.dumps(cfg, sort_keys=True, separators=(",", ":"), ensure_ascii=False).encode()
    return hashlib.sha256(blob).hexdigest()


def write_seal(path: str) -> str:
    cfg = json.load(open(path, encoding="utf-8"))
    h = config_hash(cfg)
    with open(path + SEAL_SUFFIX, "w", encoding="utf-8") as f:
        f.write(h + "\n")
    return h


def verify_seal(path: str) -> tuple[bool, str]:
    """返回 (是否一致, 说明)。任何一步读不到都算不一致 —— 宁可不装。"""
    try:
        want = open(path + SEAL_SUFFIX, encoding="utf-8").read().strip()
    except OSError:
        return False, f"no seal file {path}{SEAL_SUFFIX}"
    if not want:
        return False, "seal file is empty"
    try:
        cfg = json.load(open(path, encoding="utf-8"))
    except Exception as e:
        return False, f"cannot read config: {e}"
    got = config_hash(cfg)
    if got != want:
        return False, f"hash mismatch: seal {want[:12]}… vs computed {got[:12]}… (config edited after review)"
    return True, got[:12] + "…"


def find_cred_keys(obj, path=""):
    found = []
    if isinstance(obj, dict):
        for k, v in obj.items():
            here = f"{path}.{k}" if path else k
            if k in CRED_KEYS:
                found.append(here)
            found += find_cred_keys(v, here)
    elif isinstance(obj, list):
        for i, v in enumerate(obj):
            found += find_cred_keys(v, f"{path}[{i}]")
    return found


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("config")
    ap.add_argument("--hw")
    ap.add_argument("--seal", action="store_true", help="write the .sha256 seal for the config")
    ap.add_argument("--verify-seal", action="store_true", help="verify the seal, exit 1 on mismatch")
    a = ap.parse_args()

    if a.seal:
        try:
            h = write_seal(a.config)
        except Exception as e:
            print(f"  [FAIL] seal: {e}")
            return 1
        print(f"  [PASS] seal {h[:12]}…")
        return 0

    if a.verify_seal:
        good, detail = verify_seal(a.config)
        print(f"  [{'PASS' if good else 'FAIL'}] seal {detail}")
        return 0 if good else 1

    if not a.hw:
        print("  usage: validate.py <config> --hw <probe.json> | --seal | --verify-seal")
        return 2

    try:
        cfg = json.load(open(a.config, encoding="utf-8"))
        hw = json.load(open(a.hw, encoding="utf-8"))
    except Exception as e:
        print(f"  [FAIL] cannot read input: {e}")
        return 1

    r = Result()

    # ---------------------------------------------------------------- 凭据越界
    creds = find_cred_keys(cfg)
    if creds:
        r.fail("credentials", f"config carries {', '.join(creds[:3])}; passwords must go through the creds file only")
    else:
        r.ok("credentials", "no password in config; creds file only")

    # ---------------------------------------------------------------- 目标盘
    mods = (cfg.get("disk_config") or {}).get("device_modifications") or []
    if len(mods) != 1:
        r.fail("target disk", f"exactly one disk required, got {len(mods)}")
        r.dump()
        return 1

    mod = mods[0]
    dev = mod.get("device") or ""
    probe_disks = {d.get("device"): d for d in hw.get("disks") or []}

    if dev not in probe_disks:
        r.fail("disk exists",
               f"{dev or '(empty)'} is not in the probe result; available: {', '.join(probe_disks) or 'none'}")
        r.dump()
        return 1
    disk = probe_disks[dev]
    r.ok("disk exists", f"{dev} {disk.get('model') or '?'}")

    if not mod.get("wipe"):
        r.fail("whole-disk wipe", "wipe is not true; this installer never keeps existing data")
    else:
        r.ok("whole-disk wipe", "wipe=true")

    mounted_at = [m for p in disk.get("partitions") or [] for m in (p.get("mountpoints") or [])]
    if disk.get("mounted") or mounted_at:
        r.fail("disk busy",
               f"partitions are mounted at {', '.join(mounted_at) or 'somewhere'}; writing would fail or damage a live system")
    else:
        r.ok("disk busy", "no partition mounted")

    # ---------------------------------------------------------------- 容量
    total_mib = float(disk.get("sizeGiB") or 0) * 1024
    if total_mib < 20 * 1024:
        r.fail("min size", f"{disk.get('sizeGiB')}GiB < 20GiB")

    parts = mod.get("partitions") or []
    if not parts:
        r.fail("partition table", "no partition defined")
        r.dump()
        return 1

    used = 0.0
    for p in parts:
        ln = p.get("size") or {}
        v, u = ln.get("value"), (ln.get("unit") or "").lower()
        if u == "mib":
            used += float(v or 0)
        elif u == "gib":
            used += float(v or 0) * 1024
        elif u == "b":
            used += float(v or 0) / (1024 * 1024)
        # value=0 / unit=B 表示"吃掉剩余空间"，不计入
    if used > total_mib:
        r.fail("capacity", f"partitions sum to {gib(used)}GiB, over the {gib(total_mib)}GiB disk")
    else:
        r.ok("capacity", f"{gib(used)}GiB of {gib(total_mib)}GiB")

    # ---------------------------------------------------------------- 分区角色
    esp = parts[0]
    if (esp.get("fs_type") or "").lower() != "fat32":
        r.fail("ESP type", f"first partition is {esp.get('fs_type')}, must be fat32")
    elif esp.get("mountpoint") != "/boot":
        r.fail("ESP mountpoint", f"first partition is mounted at {esp.get('mountpoint')}, must be /boot")
    elif not any(str(f).lower() == "esp" for f in (esp.get("flags") or [])):
        r.fail("ESP flag", f"ESP flag missing (flags={esp.get('flags')}); archinstall is_efi() only accepts PartitionFlag.ESP")
    else:
        r.ok("ESP", f"/boot fat32 {esp.get('size', {}).get('value')}MiB")

    roots = [p for p in parts if p.get("mountpoint") == "/"]
    if len(roots) != 1:
        r.fail("root partition", f"{len(roots)} partition(s) mounted at /, exactly 1 required")
        r.dump()
        return 1
    root = roots[0]
    rfs = (root.get("fs_type") or "").lower()
    if rfs not in ALLOWED_FS:
        r.fail("root filesystem", f"{rfs} not in {sorted(ALLOWED_FS)}")
    else:
        r.ok("root filesystem", rfs)

    # ---------------------------------------------------------------- 挂载点
    bad_mounts = [p.get("mountpoint") for p in parts
                  if p.get("mountpoint") and p.get("mountpoint") not in ALLOWED_MOUNTS]
    if bad_mounts:
        r.fail("mountpoint allowlist", f"not allowed: {', '.join(bad_mounts)}")
    else:
        r.ok("mountpoint allowlist", "all inside the allowlist")

    others = {(p.get("fs_type") or "").lower() for p in parts[1:]}
    if len(others) > 1:
        r.fail("filesystem consistency", f"root area mixes {sorted(others)}")

    # ---------------------------------------------------------------- btrfs
    subvols = root.get("btrfs") or []
    if rfs == "btrfs" and subvols:
        names = {}
        for s in subvols:
            n, m = s.get("name"), s.get("mountpoint")
            if not n or not m:
                r.fail("btrfs subvolume", f"subvolume entry lacks name or mountpoint: {s}")
                continue
            if not str(n).startswith("@"):
                r.fail("btrfs subvolume name", f"{n} does not start with @")
            if m not in ALLOWED_MOUNTS:
                r.fail("btrfs subvolume mountpoint", f"{n} -> {m} is not allowlisted")
            names[n] = m
        if names.get("@") != "/":
            r.fail("btrfs root subvolume", "@ must mount / (archinstall derives the default root from it)")
        else:
            r.ok("btrfs subvolume", f"{len(names)} subvolumes, @ on /")
        if "/var" in names.values() or "/var/lib/pacman" in names.values():
            r.fail("btrfs /var split", "/var must not be split out (upstream explicitly advises against)")
    elif rfs == "btrfs":
        r.ok("btrfs", "empty list; archinstall default 5-subvolume layout")
    else:
        r.ok("btrfs", "n/a")

    # ---------------------------------------------------------------- 包
    pkgs = cfg.get("packages") or []
    if not isinstance(pkgs, list) or not pkgs:
        r.fail("packages", "packages is empty")
    else:
        bad = [p for p in pkgs if not isinstance(p, str) or not PKG_RE.match(p)]
        if bad:
            r.fail("package name", f"illegal: {', '.join(map(str, bad[:5]))}")
        elif "base" not in pkgs:
            r.fail("packages", "base missing")
        else:
            r.ok("packages", f"{len(pkgs)} packages, all valid")

    # ---------------------------------------------------------------- 引导
    boot = ((cfg.get("bootloader_config") or {}).get("bootloader")
            or cfg.get("bootloader") or "")
    fw_mode = (hw.get("firmware") or {}).get("mode", "").lower()
    if fw_mode == "uefi":
        if "Systemd-boot" not in boot and "Grub" not in boot:
            r.fail("bootloader", f"{boot or '(empty)'} unusable under UEFI")
        else:
            r.ok("bootloader", boot)
    else:
        r.warn("bootloader", f"firmware is {fw_mode or 'unknown'}, not UEFI")

    # ---------------------------------------------------------------- 其它
    h = cfg.get("hostname") or ""
    if not re.match(r"^[a-z0-9][a-z0-9-]*$", h):
        r.fail("hostname", f"{h!r} is not a valid hostname")
    else:
        r.ok("hostname", h)

    if not cfg.get("timezone"):
        r.fail("timezone", "not set")

    loc = cfg.get("locale_config") or {}
    if not loc.get("sys_lang") or not loc.get("sys_enc"):
        r.fail("locale", "sys_lang / sys_enc incomplete")
    else:
        r.ok("locale", f"{loc.get('sys_lang')}.{loc.get('sys_enc')}")

    for w in hw.get("warnings") or []:
        r.warn("probe note", str(w))

    print()
    r.dump()
    print()
    if r.failed:
        print("  RESULT: FAIL - fix the config, nothing gets written.")
        return 1
    print("  RESULT: all gates passed. Next: dry-run.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
