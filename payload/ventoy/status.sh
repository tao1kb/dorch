#!/bin/bash
# 双语契约：TTY/日志一律英文（内核控制台无 CJK 字形，中文全变 ?）。
export LANG=C.UTF-8 LC_MESSAGES=C.UTF-8 LC_ALL=
# qorch-status  阶段 [进度] [说明] [起始时间戳]
#
# 往 /run/qorch/status 写一行，doubao-tty 的顶栏会立刻跟着变。
# 用文件当总线：任何脚本、任何语言、任何 tty 都能发状态，不需要 socket 或守护进程。
#
#   qorch-status 探针 -1 "读 CPU / 内存 / 磁盘"          # -1 = 不定进度
#   qorch-status 写盘 62 "已写 12.4 GiB"                 # 0-100 = 定量进度
#   qorch-status 写盘 -1 "archinstall 正在写入" 1755600000  # 带起始时间，顶栏显示计时
set -u
d=/run/qorch
mkdir -p "$d" 2>/dev/null
printf '%s|%s|%s|%s\n' "${1:-}" "${2:--1}" "${3:-}" "${4:-0}" \
  > "$d/status.new" 2>/dev/null || exit 0
mv -f "$d/status.new" "$d/status" 2>/dev/null || exit 0
exit 0
