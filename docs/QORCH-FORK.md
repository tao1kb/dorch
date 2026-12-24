# qorch 立项与派生关系

## 是什么
qorch = dorch 的衍生版：同一套 Arch 安装器骨架，**qoderclicn（Qoder CN CLI 1.2.4）替代豆包 CLI 作为 AI 引擎**（2026-12-23 定为单引擎，见 `docs/ENGINES.md`），
品牌与界面换成 Quanya（全雅）VI，命名全量切到 `qorch`。发布为 `tao1kb/dorch` 的 `qoder` 分支（独立历史）。

## 与 dorch 的关系
- dorch 仓（`~/dorch`）**零改动**，继续作为上游基线。
- qorch 本地仓（`~/qorch`）从 dorch 复制后独立演进，不共享 git 历史；发布为 GitHub 仓 `tao1kb/dorch` 的 `qoder` 分支，不改动上游 `master` / `cbrch`。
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

## 验证状态（2026-12-24 更新）
| 项 | 状态 |
|---|---|
| 命名替换残留（仓内文本） | ✅ 0 |
| bash -n / py_compile | ✅ 通过 |
| 单测：stage_login / login_completion / plan 包注入 / plan 桌面注入 / plan 诊断 / validate / ui-filter / bundle 契约 / mirror / prefer_disk_boot / gfx / boot 干净度 / 下载透明度 / 确认页摘要与 qodercn 复用 / 桌面输入法契约 / zh-verify 临时根自检 | ✅ 16 项全过（见 `tests/`；`test_desktop_im.sh` 36/36，`zh-verify.sh --self-test` 7/7） |
| UI 按 Quanya 色板重编（复核页 6 行清单 + 下载透明度 + 浏览器扫码文案） | ✅ 1102104 字节，md5 `63bbcb82125f6903b7f1a32bf044e05f` |
| 二进制内嵌 `/run/qorch` 契约 | ✅ 14/14 与源码一致（`verify-ui-source.sh --strict`） |
| 引擎切换 qoderclicn | ✅ 2026-12-23 QEMU live 实测：现场下载 91.6 MB（速度/ETA 上屏）→ 扫码登录 → `--max-turns 30` 起草方案成功、校验全 PASS、dry-run 通过 → archinstall 写入 /dev/vdb 成功（seal=ok）→ bundle 写入 qoderclicn 1.2.4 与 machine 记录 |
| payload9p / 9p 宿主共享 | ✅ 已删 `boot.sh` 9p 挂载及 debug.sh/agent.sh；2026-12-23 QEMU 串口无 `9pnet_virtio` 噪声 |
| 下载透明度（ETA/详情） | ✅ 准备（源索引/依赖）、qoderclicn 拉取、安装阶段 pacman 均有 已下/总量 · 速度 · ETA；单元/本地慢速 HTTP 实测通过，QEMU live 已见下载进度与 `剩约` |
| qoderclicn 安装包 Ventoy 缓存 | ⚠️ 本地 HTTP 单测通过：首次下载存缓存（sha256 通过才改名）、缓存命中死端口也成功（零下载）、坏缓存清掉重下、不可用退回 tmpfs；真 Ventoy 盘 ≥100 MiB 场景待实机复验 ⬜ |
| 确认页配置摘要 | ⚠️ stage_review 改成自然语言 5 行（40G 磁盘/512M 启动分区+约 39.5G 系统分区/XFCE/账号/软件包类别），单测通过；2026-12-23 全新 QEMU live lvgl 确认页截图已核（`review-zh.png`，系统语言：简体中文），完整全新安装复验待完成；UI 清单 6 行并过 `verify-ui-source.sh --strict` |
| qodercn 复用到目标机 + 网页入口 | ⚠️ 安装收尾复制 `/run/qoder-cn` → `/home/arch/.qoder-cn`（go-rwx、去 tmp/logs/锁）、`qodercn`/`qorch-cli` 别名、`qodercn-web`（`qoderclicn remote-control`）、桌面「Qoder CLI」「Qoder 网页 / 手机远程」、SUMMARY 用法均已实现并有源码/单测；2026-12-23 QEMU 全新安装后目标机 `qodercn status --output json` 返回 `logged_in:true`（`auth_source=local`、`login_method=browser`），CLI 免扫码复用 ✅；`ui.language=zh-CN` 默认中文已入 live/目标/首启配置与单测（隔离 HOME 实测 TUI 中文，新 payload 全新安装实机验证 ⬜）；remote-control 实际配对仍 ⬜ |
| Xfce4 完整安装 + bundle | ✅ 2026-12-23 QEMU live：archinstall `Installation completed without any errors`、`seal=ok`；目标盘 `/opt/qoder-cli/qoderclicn` 与 live sha256 一致（`421e0b87…`）且 `--version` 报 1.2.4；`/var/lib/qorch/machine/` 5 件、`/var/log/qorch-config.json`、Xfce4/lightdm/`zh_CN.UTF-8` 齐全；桌面路径跳过 lvgl firstboot 单元 |
| 目标盘冷启动进 Xfce4 桌面 | ✅ 2026-12-23 安装后关闭 live VM，只用 OVMF + 目标盘启动（不带 `-kernel`/ISO/Ventoy 数据盘），截图确认直接进 Xfce4 中文桌面（任务栏、桌面图标、用户 arch）；本次是上一版安装的盘，确认页摘要与 qodercn 登录复用未含在内 |
| KDE / GNOME 桌面路径（QEMU 桌面台架） | ✅ 2026-12-24：20 GiB 目标盘真实装包（与 `provider/plan.sh` MAP 一致）+ 真实 `configure_desktop_im` + 目标盘不带介质冷启动；KDE SDDM 自动登录 Plasma Wayland、29 项 PASS（`kde-report.txt`），GNOME GDM 自动登录 GNOME 51.2 Wayland、43 项 PASS（`gnome-report.txt`）；`ksecretd` 存活、欢迎中心/导览抑制、fcitx 诊断与云拼音通知 0（`notify_method_calls: 0`）；KRunner / `gnome-text-editor` 实测中文候选并上屏（`typing/`）；边界：未重走 qorch live 向导/扫码/archinstall，GNOME Shell 总览候选需 kimpanel（未打包），证据 `~/qorch-work/vm-desktop/` |
| Ventoy 冷启动 / systemd 实机 | ⬜ 真机未验（QEMU 等价启动已验） |
| GitHub 分支发布（`tao1kb/dorch` → `qoder`） | ✅ 2026-12-23 推送；独立历史，不合并上游 `master` / `cbrch` |

## 已定（2026-12-23）：单引擎 qoderclicn

qianwen CLI 1.15.0 的 `chat create` 只认 API Key（扫码只授权管理命令），不符合"只扫码登录"的目标；
最终切到 **qoderclicn（Qoder CN CLI）1.2.4** 原生二进制：现场拉取并校验 sha256，
`qoderclicn login` 的 device flow URL 由 `qrencode` 画 PNG，
`plan.sh` 用 `qoderclicn -p ... --output-format json` 一次出配置。
不再需要 nodejs/npm，也不再要求 API Key。细节见 `docs/ENGINES.md` / `docs/QORCH-PROBE.md`。

