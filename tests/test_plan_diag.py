#!/usr/bin/env python3
"""plan.sh 的调用与失败诊断单测。

钉的口径（2026-12-23 扫完码后在 stage_plan rc=1、stderr 为空）：
  - -p 必须收到提示词内容，不是 prompt.txt 的路径
  - qoderclicn JSON 模式可能把错误信封写到 stdout（RAW），非零退出时必须看 RAW
  - 诊断里出现 URL / token / sk- 时必须脱敏
  - 提取块遇到 is_error 时要带出 errors，而不是只报 subtype
"""

import json
import os
import subprocess
import sys
import tempfile

R = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PLAN = os.path.join(R, "provider", "plan.sh")
SRC = open(PLAN, encoding="utf-8").read()
LINES = SRC.splitlines()

fails = 0


def check(name, cond, detail=""):
    global fails
    if cond:
        print(f"  ok   {name}")
    else:
        fails += 1
        print(f"  FAIL {name} {detail}")


def extract_block(marker):
    start = next(i for i, l in enumerate(LINES) if "<<'PY'" in l and marker in l)
    end = next(i for i in range(start + 1, len(LINES)) if LINES[i].strip() == "PY")
    return "\n".join(LINES[start + 1:end]) + "\n"


print("plan.sh 调用与失败诊断")

check("-p 传提示词内容", '-p "$PROMPT_TEXT"' in SRC and 'PROMPT_TEXT=$(cat "$PROMPT")' in SRC)
check("不再把 prompt.txt 路径传给 -p", '-p "$PROMPT"' not in SRC)
check("非零退出检查 RAW", 'grep -qiE' in SRC and '"$ERR" "$RAW"' in SRC)
check("凭据锁失败有明确提示", "CREDENTIAL_LOCK_FAILED" in SRC)
check("--max-turns 30（避免 1 轮触发 error_max_turns 47902）",
      "--max-turns 30" in SRC and "--max-turns 1 " not in SRC and "--max-turns 1\n" not in SRC)

# 1) 运行失败诊断块：错误信封 + stderr 都要出，且脱敏
diag = extract_block('"$RAW" "$ERR" "$rc"')
d = tempfile.mkdtemp(prefix="qorch-diag-")
raw = os.path.join(d, "raw.txt")
err = os.path.join(d, "err.txt")
env = {
    "type": "result",
    "subtype": "error_during_execution",
    "is_error": True,
    "error_code": "CREDENTIAL_LOCK_FAILED",
    "errors": [
        "Another Qoder CLI process is updating your saved login. "
        "token=abc123 https://qoder.cn/device?machine_token=LEAKME sk-abcdef123456"
    ],
}
open(raw, "w", encoding="utf-8").write(json.dumps(env))
open(err, "w", encoding="utf-8").write(
    "\x1b[31mNot logged in · Please run /login https://qoder.cn/device?machine_token=ERRSECRET\x1b[0m\n"
)
r = subprocess.run([sys.executable, "-", raw, err, "1"], input=diag,
                   text=True, capture_output=True)
out = r.stdout
check("诊断块正常退出", r.returncode == 0, r.stderr)
check("带出错误信封与 errors", "model error envelope" in out
      and "CREDENTIAL_LOCK_FAILED" in out and "Another Qoder CLI process" in out, out)
check("同时带出 stderr", "model stderr tail" in out and "Not logged in" in out, out)
check("URL/token/sk- 已脱敏",
      all(x not in out for x in ("LEAKME", "ERRSECRET", "abc123", "sk-abcdef123456", "https://")),
      out)
check("脱敏标记存在", "<url>" in out and "<redacted>" in out, out)

# 2) 非 JSON 的 RAW：脱敏 stdout_tail
raw2 = os.path.join(d, "raw2.txt")
err2 = os.path.join(d, "err2.txt")
open(raw2, "w", encoding="utf-8").write(
    "fatal: upstream error token=SECRET2 https://qoder.cn/x?machine_token=SECRET3\n")
open(err2, "w", encoding="utf-8").write("")
r2 = subprocess.run([sys.executable, "-", raw2, err2, "1"], input=diag,
                    text=True, capture_output=True)
out2 = r2.stdout
check("非 JSON RAW 走 stdout_tail", "stdout_tail" in out2 and "upstream error" in out2, out2)
check("stdout_tail 已脱敏",
      all(x not in out2 for x in ("SECRET2", "SECRET3", "https://")), out2)

# 3) 抽取块：is_error 带 errors 且脱敏
extract = extract_block('"$RAW" "$CFG_TMP" "$EXTRACT_ERR"')
raw3 = os.path.join(d, "raw3.txt")
cfg3 = os.path.join(d, "cfg3.json")
err3 = os.path.join(d, "err3.txt")
open(raw3, "w", encoding="utf-8").write(json.dumps(env))
r3 = subprocess.run([sys.executable, "-", raw3, cfg3, err3], input=extract,
                    text=True, capture_output=True)
combined = r3.stdout + r3.stderr
check("抽取块拒绝 is_error", r3.returncode != 0, combined)
check("抽取块报告 errors 文本", "Another Qoder CLI process" in combined, combined)
check("抽取块错误信息脱敏",
      all(x not in combined for x in ("LEAKME", "abc123", "sk-abcdef123456", "https://")),
      combined)

print("plan.sh 调用与失败诊断单测：" + ("全部通过" if fails == 0 else f"{fails} 条失败"))
sys.exit(1 if fails else 0)
