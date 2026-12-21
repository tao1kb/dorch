# cbrch 运行时探针报告（CodeBuddy CLI）

> 状态：`staged`（只读探针，未建仓、未改任何产品代码）。本报告只记录实测，不把未验证项写成通过。
> 目的：判断 CodeBuddy CLI 能否替代豆包 CLI 做 dorch 衍生品的"运行时大脑"。

## 环境 / 命令

- CLI：`/home/arch/.local/bin/codebuddy` → `@tencent-ai/codebuddy-code/bin/codebuddy`
- 版本：`codebuddy --version` → `2.191.3`

## 能做什么（实测）

| 能力 | 证据 | 结论 |
|---|---|---|
| 非交互输出 | `--help`: `-p, --print` "Print response and exit (useful for pipes)"；`--output-format text\|json\|stream-json`、`--input-format text\|stream-json`、`--include-partial-messages` | ✅ 有，且支持结构化输出 |
| 最小模型 ping | `codebuddy -p "Reply with exactly: OK" --output-format text` → 输出 `OK`，`rc=0`，耗时 9 s | ✅ 真实模型返回，非伪造 |
| 凭据落盘 | `~/.codebuddy/local_storage/entry_*.info` 文件 mode `600` | ✅ 文件权限 0600 |
| 会话续接 | `-r, --resume [sessionId]` | ✅ 有（旧会话 resume 可用） |
| 权限模式 | `-y/--dangerously-skip-permissions`、`--permission-mode <mode>`、`--subagent-permission-mode` | ✅ 有；但 `-y` 仍对 HIGH/CRITICAL 提问，不适合无人值守 |

token usage：本次用 `--output-format text`，输出未暴露 usage 字段；未为取 usage 额外调用模型（避免多耗配额）。如需，后续用 `--output-format json` 取。

## 不能做 / 未验证（不得写成通过）

- **扫码登录入口未找到**：`--help` 没有 `login`/`auth` 子命令，也没有 `--qr`/`--qr=png` 之类选项；登录疑似在交互式 TUI 内（如 `/login`），**未实测**。首启出码闭环需要用户手机扫码 → 写 ASK，不硬造。
- **凭据目录权限**：`~/.codebuddy` 为 `755`，不是规划要求的 `0700`（文件已 0600）。cbrch 若采纳需先 `chmod 700`。
- **grant 机制**：`--help` 未见 grant 相关项，未验证。
- **`-p` 语义差异（关键）**：豆包 CLI 的 `-p "prompt"` 中 `-p` 是 prompt 参数；CodeBuddy 的 `-p/--print` 是"非交互输出"开关，prompt 是位置参数。迁移 provider 时不能照抄 `doubao -p "..."` 写法，必须改成 `codebuddy -p "..."`（这里 `-p` 为开关、后接 prompt）或显式 `--print`。
- **结构化输出未做端到端解析**：仅确认 `--output-format json` 选项存在，未跑通"模型直出 archinstall 配置"的解析链路。

## 与豆包 CLI 差异（迁移注意）

| 维度 | 豆包 CLI（dorch 现状） | CodeBuddy CLI（cbrch 候选） |
|---|---|---|
| 登录 | `doubao login --qr=png` 输出 PNG 路径，LVGL 画码；`doubao auth status` 判登录 | 无 CLI 级 `--qr`；登录方式待验证（疑似 TUI `/login`），需用户扫码 → ASK |
| 非交互 | `doubao -p "prompt"` | `codebuddy -p "prompt"`（`-p` 是 print 开关，非 prompt 标志） |
| 结构化输出 | 依 CLI 自身 | `--output-format json\|stream-json` 可用（未端到端） |
| 凭据 | `~/.local/share/doubao_cli` | `~/.codebuddy/local_storage/`（文件 0600，目录 0755） |
| 会话续接 | 有 | `-r/--resume [sessionId]` |

## 三件套结论（非交互 + 扫码 + 凭据落盘）

- 非交互 ✅、凭据落盘 ✅（文件权限）、扫码登录 ⚠️ 未找到 CLI 入口。
- 按规划：**停在探针报告，不硬造**；cbrch 骨架/闭环等扫码方式经用户验证后再开。

> **测试说明**：上述登录态由作者个人使用 **CodeBuddy** 做登录测试（人工值守）。上面"扫码登录入口未找到"指 CLI 未提供 `--qr` 那样的脚本化出码开关，并非作者没登录过——作者本人的登录态是交互式完成的，故本仓按"预先登录 + 启动校验"设计。产品本身不绑定 CodeBuddy 以外的登录方式；这里提及仅说明本次测试环境，不构成产品依赖或背书。

## 登录方式追问（只读，2026-12-21）

按三分类裁决逐项查证：

| 方式 | 查证结果 | 判定 |
|---|---|---|
| device code / loopback / verification URI | `--help` 无相关选项；安装包内 `device_code` 命中在 A2A 发现代码（非登录），`verification_uri` 0 命中 | ❌ 未见可脚本化设备码 |
| QR / OAuth 登录子命令 | `--help` 无 `login`/`auth` 子命令、无 `--qr`；`config` 子命令只管配置项，无认证项 | ❌ 未见 CLI 级扫码入口 |
| 环境变量 / 配置注入 | 凭据已预置在 `~/.codebuddy/local_storage/entry_*.info`（文件 0600，目录 0755）；`--help` 无凭据注入开关 | ✅ 现有登录态是预置/环境注入型 |

**结论：归入第 2 类「只能环境变量/配置注入 → cbrch 定位'预先登录'，不承诺首启出码」。**
（第 3 类"都没有"不成立：凭据确实存在且可用；第 1 类设备码无证据，不硬造。）

## cbrch 首启设计（据结论）

- 首启**不出二维码**：改为"预先登录 + 启动即校验"。
- 首启流程：跑最小 `codebuddy -p "ping"`（非交互）→ 有真实返回则判为已登录并继续；失败则显示"请先在宿主环境完成 CodeBuddy 登录"的文字提示，**不弹码、不造码**。
- 凭据目录：cbrch 采纳前把 `~/.codebuddy` 从 0755 收紧到 0700（文件已 0600）。
- 与 dorch 的差异写进 README：dorch 首启主动出码扫码；cbrch 首启只校验预登录态。

## 下一步 ASK

1. 是否采纳"预先登录"首启设计（不出码、启动校验）作为 cbrch 的契约。
2. 是否将 `~/.codebuddy` 收紧到 0700（cbrch 采纳前）。
3. 是否用 `--output-format json` 再取一次 token usage（需用户同意额外模型调用）。
