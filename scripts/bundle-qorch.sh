#!/usr/bin/env bash
# 历史脚本：dorch 用它把豆包运行时整树塞进镜像。
# qorch 走的是另一条路 —— 引擎不内置，登录阶段由 /usr/local/bin/qorch-engines
# 从 static.qoder.com.cn 现场拉 qoderclicn 并校验 sha256（约 91.6 MB 下载 / 205 MiB 落盘）。
# 保留文件名只为不打断仍引用它的旧文档；调用即明确报错，不再产出 runtime/。
echo "qorch 不内置 CLI 运行时：引擎在登录阶段现场拉，见 payload/ventoy/pull-engines.sh" >&2
exit 1
