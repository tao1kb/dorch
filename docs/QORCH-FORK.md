# qorch 立项与派生关系

## 是什么
qorch = dorch 的衍生版：同一套 Arch 安装器骨架，**qianwen CLI 替代豆包 CLI 作为 AI 引擎**（2026-12-23 收敛为单引擎，见 `docs/ENGINES.md`），
品牌与界面换成 Quanya（全雅）VI，命名全量切到 `qorch`。私仓 + Release 发布。

## 与 dorch 的关系
- dorch 仓（`~/dorch`）**零改动**，继续作为上游基线。
- qorch 是独立仓（`~/qorch`），从 dorch 复制后独立演进，不共享 git 历史。
- 同一处修复要回流时，走"qorch 改 → 核对可回灌 → 手工补到 dorch"，不做自动 merge。

## 命名映射（第一阶段已落地）
| 项 | dorch | qorch |
|---|---|---|
| 仓 / 项目名 | dorch | qorch |
| 运行时契约目录 | `/run/dorch` | `/run/qorch` |
| 界面二进制 | `dorch-ui` | `qorch-ui` |
| 向导 | `dorch-wizard` | `qorch-wizard` |
| systemd | `dorch-console/ui/firstboot.service` | `qorch-console/ui/firstboot.service` |
| Ventoy payload 目录 | `DORCH` | `QORCH` |
| hostname | `dorch` | `qorch` |
| EFI 入口 | `01-dorch.conf` | `01-qorch.conf` |
| 打包脚本 | `bundle-dorch.sh` | `bundle-qorch.sh` |

范围内文本替换 430 处 / 48 文件；`docs/` 下四份历史记录（审计、12-21 发布说明、评审结论、踩坑清单）
保留 dorch 原名，避免把 dorch 时期的实测写成 qorch 的。

## VI
- 来源：`Quanya_交付包_20261208`（亮版 V2.1 + 暗色 V1.0），令牌随仓 `docs/vi-ref/`。
- 实现：`ui/main.c` 头部色板宏 = Quanya 令牌；红从 dorch 的"并入墨黑"恢复为 `#A82C22`，只做印（编号/失败）。
- 文档：`docs/brand.md` 已按全雅规范重写，含"屏幕适配"一处说明。

## 验证状态（2026-12-23）
| 项 | 状态 |
|---|---|
| 命名替换残留（仓内文本） | ✅ 0 |
| bash -n / py_compile | ✅ 通过 |
| 单测：plan 包注入 / validate / ui-filter / bundle 契约 / mirror / prefer_disk_boot | ✅ 25+18+15+6+9 全过 |
| UI 按 Quanya 色板重编 | ✅ 1101552 字节，md5 `af35f8a8…` |
| 二进制内嵌 `/run/qorch` 契约 | ✅ 13/13 与源码一致 |
| Qwen Code 接入（登录/安装/日志过滤） | ⬜ 未开始 |
| Ventoy 冷启动 / systemd 实机 | ⬜ 未验 |
| 私仓与 Release | ⬜ 未建 |

## 已定（2026-12-23）：单引擎 qianwen

引擎范围从"Qwen 三通道"收敛为**只留 qianwen CLI**：Qoder CN 与 Qwen Code 的 agent 能力
qorch 用不上（`plan.sh` 只需一次性出 JSON），体积却差 8–12 倍。
认证走 qianwen 的 device flow（`auth login --init-only` → `verification_url`），
二维码由本项目 `qrgen.js` 生成，不依赖 CLI 自己出图。细节见 `docs/ENGINES.md`。

