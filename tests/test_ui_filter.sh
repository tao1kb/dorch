#!/bin/bash
# ui-filter.sh 的单测：喂合成日志，断言"该上屏的留下、不该上屏的不许出现"。
# 用例全部来自实际踩过的形状（npm 进度、二维码契约、上游乱印字段、凭据字样）。
set -u
F="$(dirname "$0")/../payload/ventoy/ui-filter.sh"
[ -f "$F" ] || { echo "找不到 ui-filter.sh"; exit 1; }
. "$F"

pass=0; fail=0
keep() {  # keep <说明> <一行输入>
  printf '%s\n' "$2" | dorch_ui_filter | grep -qF "$2" \
    && { pass=$((pass+1)); } \
    || { fail=$((fail+1)); echo "应保留但被丢了: $1  << $2"; }
}
drop() {
  printf '%s\n' "$2" | dorch_ui_filter | grep -qF "$2" \
    && { fail=$((fail+1)); echo "应丢弃但漏上屏: $1  << $2"; } \
    || { pass=$((pass+1)); }
}

# 该留的：我方日志、错误行、npm 汇总、二维码契约、状态句、ANSI 后仍应识别
keep "我方 info 行"      "[12:34:56] registry latest = 2.41.1 (pin 2.40.2)"
keep "我方错误行"        "!! npm install failed (exit 1)"
keep "npm 安装汇总"      "added 158 packages in 27s"
keep "二维码契约行"      "QR_IMAGE=/tmp/qr.png"
keep "登录成功"          "登录成功"
keep "未登录状态"        "not logged in"
keep "安装阶段提示"      "Installing doubao CLI 2.41.1"

# 不该留的：进度条、卷屏噪声、上游乱印、凭据类
drop "进度条"            "[####------] 45%"
drop "下载计数"          "Total (  12/158)"
drop "下载速率"          "downloading  3.2 MiB  1.1 MiB/s"
drop "npm 探版本"        "npm view @bytedance/doubao-cli version --registry=https://registry.npmmirror.com"
drop "上游多印字段"      "user=arch host=bookbook-arch tty=/dev/tty1"
drop "浏览器进程行"      "/tmp/org.chromium.Chromium.abc --type=renderer"
drop "token 字样"        "token gho_ABCDEFGHIJKLMNOPQRSTUVWXYZ012345"
drop "Bearer 头"         "Authorization: Bearer eyJhbGciOiJIUzI1NiJ9"
drop "npm 令牌"          "npm_9f8e7d6c5b4a39281706f5e4d3c2b1a0"
drop "密码字样"          "password=hunter2"
drop "空行"              ""

printf 'ui-filter 单测：%d 通过，%d 失败\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
