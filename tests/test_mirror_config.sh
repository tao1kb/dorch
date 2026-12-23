#!/bin/bash
# mirror.conf 的单测：确认"源地址只有一处"这件事真的成立，而不是口头约定。
set -u
R="$(cd "$(dirname "$0")/.." && pwd)"
CONF="$R/payload/ventoy/mirror.conf"
pass=0; fail=0
ok() { pass=$((pass+1)); }
no() { fail=$((fail+1)); echo "失败: $*"; }

# 1) 默认值：干净环境下 source 出来的就是挂在那里的那一个
[ -f "$CONF" ] || { echo "找不到 mirror.conf"; exit 1; }
got=$(env -u QORCH_PACMAN_MIRROR bash -c '. "$1"; printf %s "$QORCH_PACMAN_MIRROR"' _ "$CONF")
[ "$got" = "https://mirrors.aliyun.com/archlinux" ] && ok || no "默认值不对：$got"

# 2) 环境变量覆盖生效
got=$(QORCH_PACMAN_MIRROR=https://mirror.example.org/archlinux bash -c '. "$1"; printf %s "$QORCH_PACMAN_MIRROR"' _ "$CONF")
[ "$got" = "https://mirror.example.org/archlinux" ] && ok || no "环境变量没覆盖：$got"

# 3) 内核参数覆盖生效（用假 cmdline？做不到——这里只验格式解析：带 qorch.mirror= 的行会被认）
#    真机验证靠 Ventoy 启动项实测，脚本层只保证 conf 里确实有这个分支。
grep -q 'qorch.mirror=' "$CONF" && ok || no "conf 里没有内核参数覆盖逻辑"

# 4) 除 mirror.conf 之外，入盘的 .sh 都不许再出现镜像域名
#    两个显式例外：
#      profile/  —— ISO 构建侧（customize_airootfs.sh 在构建期跑），按"不动 ISO"的约束原样保留
#      payload/ventoy/QORCH/  —— 装配产物（gitignore），由 make-ventoy-payload.sh 重新生成
hits=$(git -C "$R" grep -ln 'mirrors\.aliyun\.com' -- '*.sh' \
        ':!profile/*' ':!tests/test_mirror_config.sh' 2>/dev/null || true)
[ -z "$hits" ] && ok || no "还有脚本硬写镜像域名：$hits"

# 5) 两个消费方都必须 source mirror.conf（改一处两边一起变）
for f in boot.sh prepare-live.sh; do
  grep -q 'mirror\.conf' "$R/payload/ventoy/$f" && ok || no "$f 没引用 mirror.conf"
done

printf 'mirror.conf 单测：%d 通过，%d 失败\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
