#!/usr/bin/env python3
"""validate.py 的门禁测试 —— 对齐治理后的架构（模型直出 archinstall 配置）。

为什么重写而不是补一个函数：
  治理提交 f11bf16 删了 plan.json 这层中间结构，validate.py 从"校验 plan"
  改成"校验 archinstall 配置 + 现场探针"。旧测试里 check_identity / check_disk /
  check_layout / manifest_hash 全部随之消失，测试从那时起就一直报
  AttributeError，等于门禁没有回归保护。

所以：
  - 校验类用例改成**跑真实入口**（子进程调 validate.py），断言退出码与 FAIL 项名，
    不做函数级 mock —— 门禁的语义就是"这个命令行在真实输入下会不会放行"。
  - 完整性封口没有等价替代：真人评审看的是 review.txt，archinstall 读的是同一个
    文件，中间隔着账号密码与 dry-run。旧 manifestHash 保护的结构（plan）没了，
    保护的目的还在，所以封口挪到新载体（配置内容的规范哈希 + .sha256 侧车），
    这里一并测：同内容不同键序要同哈希、改内容必须拒、缺侧车必须拒。

    python3 tests/test_validate.py
"""
import copy
import json
import os
import shutil
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
VALIDATOR = os.path.join(HERE, "..", "provider", "validate.py")

HW = {
    "firmware": {"mode": "uefi", "secureBoot": False},
    "cpu": {"model": "QEMU", "threads": 4},
    "memoryMiB": 8192,
    "disks": [
        {
            "device": "/dev/vda",
            "model": "QEMU HARDDISK",
            "serial": "TESTSERIAL0001",
            "sizeGiB": 40,
            "mounted": False,
            "partitions": [
                {"device": "/dev/vda1", "mountpoints": []},
                {"device": "/dev/vda2", "mountpoints": []},
            ],
        }
    ],
    "warnings": [],
}

CFG = {
    "config_version": "1.0",
    "hostname": "qorchbox",
    "timezone": "Asia/Shanghai",
    "locale_config": {"sys_lang": "zh_CN", "sys_enc": "UTF-8"},
    "packages": ["base", "linux", "linux-firmware", "networkmanager", "sudo", "vim"],
    "disk_config": {
        "device_modifications": [
            {
                "device": "/dev/vda",
                "wipe": True,
                "partitions": [
                    {
                        "type": "primary",
                        "start": {"value": 1, "unit": "MiB"},
                        "size": {"value": 512, "unit": "MiB"},
                        "mountpoint": "/boot",
                        "fs_type": "fat32",
                        "flags": ["boot", "esp"],
                        "status": "create",
                    },
                    {
                        "type": "primary",
                        "size": {"value": 0, "unit": "B"},
                        "mountpoint": "/",
                        "fs_type": "btrfs",
                        "btrfs": [],
                        "status": "create",
                    },
                ],
            }
        ]
    },
    "bootloader_config": {"bootloader": "Systemd-boot"},
}


def part(cfg, i):
    return cfg["disk_config"]["device_modifications"][0]["partitions"][i]


# ---------------------------------------------------------------- 校验用例
CASES = []


def case(name, mutate, expect_rc, expect_fail=None):
    CASES.append((name, mutate, expect_rc, expect_fail))


case("基准配置应通过", lambda c, h: None, 0)

case("wipe=false 必须否决",
     lambda c, h: c["disk_config"]["device_modifications"][0].__setitem__("wipe", False),
     1, "whole-disk wipe")

case("目标盘不在探针里必须否决",
     lambda c, h: c["disk_config"]["device_modifications"][0].__setitem__("device", "/dev/nope"),
     1, "disk exists")

case("目标盘有分区挂着必须否决",
     lambda c, h: h["disks"][0].__setitem__("mounted", True),
     1, "disk busy")

case("ESP 缺 esp 标志必须否决",
     lambda c, h: part(c, 0).__setitem__("flags", ["boot"]),
     1, "ESP flag")

case("ESP 不挂 /boot 必须否决",
     lambda c, h: part(c, 0).__setitem__("mountpoint", "/efi"),
     1, "ESP mountpoint")

case("根分区文件系统越界必须否决",
     lambda c, h: part(c, 1).__setitem__("fs_type", "zfs"),
     1, "root filesystem")

case("多余分区挂越界点必须否决",
     lambda c, h: c["disk_config"]["device_modifications"][0]["partitions"].append(
         {"type": "primary", "size": {"value": 1024, "unit": "MiB"},
          "mountpoint": "/srv", "fs_type": "ext4", "status": "create"}),
     1, "mountpoint allowlist")

case("包名注入必须否决",
     lambda c, h: c["packages"].append("linux; rm -rf /"),
     1, "package name")

case("缺 base 必须否决",
     lambda c, h: c.__setitem__("packages", ["linux", "sudo"]),
     1, "packages")

case("配置里出现凭据字段必须否决",
     lambda c, h: c.__setitem__("users", [{"name": "arch"}]),
     1, "credentials")

case("非法主机名必须否决",
     lambda c, h: c.__setitem__("hostname", "Bad Host!"),
     1, "hostname")

case("缺时区必须否决",
     lambda c, h: c.__setitem__("timezone", ""),
     1, "timezone")

case("btrfs 空数组=接受（archinstall 默认 5 子卷基线）",
     lambda c, h: None, 0)

case("btrfs 显式 @ 挂 / 应通过",
     lambda c, h: part(c, 1).__setitem__("btrfs", [{"name": "@", "mountpoint": "/"}]),
     0)

case("btrfs 没有 @ 挂 / 必须否决",
     lambda c, h: part(c, 1).__setitem__("btrfs", [{"name": "@home", "mountpoint": "/"}]),
     1, "btrfs root subvolume")

case("btrfs 单独切 /var 必须否决",
     lambda c, h: part(c, 1).__setitem__(
         "btrfs", [{"name": "@", "mountpoint": "/"}, {"name": "@var", "mountpoint": "/var"}]),
     1, "btrfs /var split")


def run_validator(cfg, hw):
    d = tempfile.mkdtemp(prefix="validate-test-")
    try:
        cp, hp = os.path.join(d, "archinstall.json"), os.path.join(d, "hw.json")
        json.dump(cfg, open(cp, "w", encoding="utf-8"), ensure_ascii=False)
        json.dump(hw, open(hp, "w", encoding="utf-8"), ensure_ascii=False)
        p = subprocess.run([sys.executable, VALIDATOR, cp, "--hw", hp],
                           capture_output=True, text=True)
        fails = [ln.split("] ", 1)[1].split(" — ")[0].strip()
                 for ln in p.stdout.splitlines() if ln.strip().startswith("[FAIL]")]
        return p.returncode, fails, p.stdout
    finally:
        shutil.rmtree(d, ignore_errors=True)


# ---------------------------------------------------------------- 封口用例
def seal_tests():
    """配置封口：同内容不同写法 -> 同哈希；内容一变 -> 必须拒；缺侧车 -> 必须拒。"""
    results = []
    d = tempfile.mkdtemp(prefix="seal-test-")
    try:
        cp = os.path.join(d, "archinstall.json")
        json.dump(CFG, open(cp, "w", encoding="utf-8"), ensure_ascii=False, indent=2)

        def run(*args):
            return subprocess.run([sys.executable, VALIDATOR, cp, *args],
                                  capture_output=True, text=True)

        def check(name, cond):
            results.append((name, bool(cond)))

        p = run("--seal")
        check("--seal 写出侧车", p.returncode == 0 and os.path.exists(cp + ".sha256"))

        p = run("--verify-seal")
        check("未改动的配置复核通过", p.returncode == 0)

        # 键序/缩进变化不该影响语义哈希
        reordered = {k: CFG[k] for k in reversed(list(CFG.keys()))}
        json.dump(reordered, open(cp, "w", encoding="utf-8"), ensure_ascii=False, indent=4)
        p = run("--verify-seal")
        check("只改键序/缩进仍通过（规范哈希）", p.returncode == 0)

        # 改一个真正影响写盘结果的字段
        tampered = copy.deepcopy(CFG)
        tampered["disk_config"]["device_modifications"][0]["device"] = "/dev/vdb"
        json.dump(tampered, open(cp, "w", encoding="utf-8"), ensure_ascii=False)
        p = run("--verify-seal")
        check("换目标盘后复核必须失败", p.returncode == 1 and "hash mismatch" in p.stdout)

        # 包注入必须在封口之前（plan.sh 的顺序）：注入→封口→复核应通过；
        # 封口后再改包列表必须拒装 —— 这是 seal 顺序 bug 的回归保护。
        injected = copy.deepcopy(CFG)
        pk = list(injected.get("packages") or [])
        for need in ("qrencode", "freetype2", "wqy-microhei"):
            if need not in pk:
                pk.append(need)
        injected["packages"] = pk
        json.dump(injected, open(cp, "w", encoding="utf-8"), ensure_ascii=False, indent=2)
        p = run("--seal")
        check("注入包后封口可写", p.returncode == 0)
        p = run("--verify-seal")
        check("注入包→封口→复核通过", p.returncode == 0)

        post = copy.deepcopy(injected)
        post["packages"].append("post-seal-extra")
        json.dump(post, open(cp, "w", encoding="utf-8"), ensure_ascii=False)
        p = run("--verify-seal")
        check("封口后改包必须失败", p.returncode == 1 and "hash mismatch" in p.stdout)

        # 侧车丢了也要 fail-closed
        json.dump(CFG, open(cp, "w", encoding="utf-8"), ensure_ascii=False)
        os.remove(cp + ".sha256")
        p = run("--verify-seal")
        check("缺侧车必须失败（fail-closed）", p.returncode == 1)
    finally:
        shutil.rmtree(d, ignore_errors=True)
    return results


def main():
    hard_fail = 0
    total = 0

    for name, mutate, expect_rc, expect_fail in CASES:
        total += 1
        cfg, hw = copy.deepcopy(CFG), copy.deepcopy(HW)
        mutate(cfg, hw)
        rc, fails, _ = run_validator(cfg, hw)
        ok = (rc == expect_rc) and (expect_fail is None or expect_fail in fails)
        if not ok:
            hard_fail += 1
            print(f"  FAIL  {name}\n        期望 rc={expect_rc} 且否决 {expect_fail or '无'}，"
                  f"实际 rc={rc} 否决 {fails or '无'}")
        else:
            print(f"  ok    {name:<32} rc={rc} {('拦下 ' + expect_fail) if expect_fail else ''}")

    for name, passed in seal_tests():
        total += 1
        if not passed:
            hard_fail += 1
            print(f"  FAIL  封口：{name}")
        else:
            print(f"  ok    封口：{name}")

    print(f"\n{total - hard_fail}/{total} 通过")
    return 0 if hard_fail == 0 else 1


if __name__ == "__main__":
    sys.exit(main())
