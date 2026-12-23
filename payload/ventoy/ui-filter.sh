#!/bin/bash
# qorch · 界面瀑布流过滤器：把 CLI / 安装日志压成"只该上屏的那几行"
#
# 为什么改成白名单：以前是 grep -viE 黑名单（剔除 npm/registry/用户 ID/QR_IMAGE…），
# 黑名单天生会漏——上游换一种说法、多印一个字段，就漏到用户屏幕上。反过来做：
# 只放行下面明确认识的形状，认不出的一律当"不该给你看"。
#
# 用法： tail -c 20000 "$LOG" | tr '\r' '\n' | qorch_ui_filter | tail -n 14
# 测试： tests/test_ui_filter.sh

qorch_ui_filter() {
  sed -E 's/\x1B\[[0-9;]*[A-Za-z]//g' \
  | grep -aE '^\[[0-9][0-9]:[0-9][0-9]:[0-9][0-9]\] |^!! |^added [0-9]+ packages? in |^QR_IMAGE=[^[:space:]]+\.png$|登录成功|Login successful|already logged in|not logged in|^npm (ERR!|error )|^(Scanning|Waiting|Installing|Downloading|Starting|Preparing)( |$)' \
  | grep -avE 'gho_|ghp_|ghs_|github_pat_|npm_[A-Za-z0-9]{16,}|Bearer [A-Za-z0-9]|password|passwd|machine_token|challenge=|client_id=|https?://'
}
