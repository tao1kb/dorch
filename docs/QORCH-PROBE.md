# QORCH 探针报告（qianwen CLI）

写于 2026-12-23。范围：只读探针，未改 dorch / darch / cbrch，未跑 VM，未写入任何真实凭据。
本机执行环境：Linux，node v22.23.2，npm 10.9.8；探针树 `/home/arch/qorch-work/qianwen-probe/`。

结论先行：**安装与出码链路成立，模型调用这一跳没有验**（本机没有 API Key，也没有真人扫码），
所以本报告把「出码」标 ✅、「调模型」标 ⬜，不混着说。

## 1. 安装 / 版本 / 来源 / 命令面

| 项 | 实测 |
|---|---|
| 包 | `@qianwenai/qianwen-cli` |
| 版本 | `1.15.0`（`qianwen version` 输出 `{"version":"1.15.0"}`，rc=0） |
| 入口 | `node_modules/@qianwenai/qianwen-cli/dist/bin/qianwen.js`（纯 JS，无原生二进制） |
| 源码 | npm registry（`https://registry.npmmirror.com` 可用） |
| 依赖规模 | node_modules 25 MB；`npm ls --all` 68 行（≈44 个实际包） |

顶层命令面（`qianwen --help` 实录）：`chat` / `image` / `video` / `audio` / `model3d` / `music` /
`models` / `task` / `docs` / `auth` / `workspace` / `usage` / `benefit` / `billing` /
`subscription` / `doctor` / `config` / `completion` / `version` / `plugin` / `api` / `yunqi` /
`support` / `update` / `skills`。

**一处必须纠正的假设**：任务书里的 `qwen -p "Reply with exactly: OK"` 不适用于本 CLI。
qianwen **没有 `-p`**；单轮调用是位置参数形式：

```
qianwen chat create "<prompt>" --format json [--model <id>] [--api-key <key>] [--request <json|@file|->]
```

`-p` 属于 qwen-code（另一个 CLI）。qorch 的 `plan.sh` 用的是 `chat create --request @file --format json`，
与这份 CLI 的命令面一致。

## 2. Device Flow（无浏览器）

`qianwen auth login --help`：`--init-only`（输出 device code 后立刻退出，供非交互使用）、
`--complete`、`--timeout <秒>`（默认 120）。

在**全新隔离目录**（`HOME` / `XDG_CONFIG_HOME` / `QIANWEN_CONFIG_DIR` 全部指向临时目录）跑
`auth login --init-only --format json`，rc=0，stdout 433 字节：

```json
{"events":[{"event":"device_code",
            "verification_url":"https://account.qianwenai.com/sso/...（230 字符，含 auth_token，不在此贴出）",
            "expires_in":300,"expires_in_seconds":300,
            "next_step":"qianwen auth login --complete"}]}
```

stderr 一行提示：`Open the URL to authorize, then run \`qianwen auth login --complete\` to complete login.`

落盘（只读观察，未打印内容）：

| 路径 | 权限 | 说明 |
|---|---|---|
| `<QIANWEN_CONFIG_DIR>/` | **0755** | 目录**没有**收紧到 0700 —— 与任务书假设不符 |
| `<QIANWEN_CONFIG_DIR>/.device-flow-pending` | 0644 | 待完成标记 |
| `<QIANWEN_CONFIG_DIR>/device` | **0600** | 37 字节，非 JSON，以 `b` 开头（形似 base64 device id） |

⬜ **未验**：完整扫码后（`--complete` 成功）新增的凭据文件叫什么、权限是否 0600、目录是否被收紧。
这一步需要真人扫一次码，本机没有做，所以不写"凭据目录 0700"。

建议（不是已验）：`pull-engines.sh` / `login.sh` 在建 `$QENG` 后自己 `chmod 700`，不依赖 CLI 收权限。

## 3. 最小模型 ping

⬜ **未验**。没有 `QIANWEN_API_KEY` / `DASHSCOPE_API_KEY`，也不在探针里替你扫码，
所以"回复内容、耗时、rc、是否混中文"这四项全部空着，等有凭据再跑。

已抓到的是**无凭据时的真实行为**（隔离目录，`chat create "Reply with exactly: OK" --format json`）：

- rc=2，stdout 空
- stderr 是 JSON：`{"error":{"code":"AUTH_REQUIRED","message":"Missing API key. Set QIANWEN_API_KEY / DASHSCOPE_API_KEY, or pass --api-key. Create one at https://platform.qianwenai.com/home/api-keys (shown once).","exit_code":2}}`

据此改了 `provider/plan.sh`：rc≠0 时先解析 stderr 的 `error.code`，`AUTH_REQUIRED` 直接报
"还没登录 qianwen"，不再一律说成"模型没有输出"（后者会把未登录误诊成引擎故障）。

顺带确认：`chat create --api-key <key>` 存在（help 标为 tier 0），
即 **有 key 时可以完全不走 auth login**，这对"目标机首启"是个可用选项。

## 4. 环境依赖

| 项 | 实测 |
|---|---|
| node | v22.23.2（本机）；live 侧 `profile/packages.x86_64` 第 59 行已含 `nodejs` |
| npm | 10.9.8 |
| 运行时体积 | 下载约 7 MiB / 落盘约 25 MiB（node_modules 实测 25 MB） |
| 原生依赖 | 无（ldd 不适用，纯 JS） |
| 出码依赖 | `qrcode-generator`（已在 qianwen 依赖树内，`qrgen.js` 直接复用，不额外装） |

## 5. 凭据策略

**不能照搬 doubao 的结论。** doubao 的登录态绑 OSCrypt + device identity（machine-id 派生），
跨机器必失败；qianwen 的落点与绑定关系**本机未验**，所以这里给的是"设计选择 + 待验项"：

- 当前 qorch 走的是：**API Key 优先**（`QIANWEN_API_KEY` / `DASHSCOPE_API_KEY` 直接视为已登录），
  否则 device flow 扫码；`stage_bundle` 只搬 `node_modules`，**不搬凭据**，目标机首启自己登录。
- 这个选择成立的前提是 "device 文件在另一台机器上不可复用"或"API Key 可复用"。
  前者未验，后者按 CLI 设计（`--api-key` / 环境变量）可以直接成立。
- ⬜ **未验**：把 `<QIANWEN_CONFIG_DIR>/device` 与 complete 后的凭据文件复制到另一 HOME，
  `auth status` 是否仍 `authenticated: true`。验法：两台隔离目录 + 一次真人扫码，20 分钟。
- 不验证就不写"可继承"，也不写"必须重登"。

## 与 qorch 现状的对应（2026-12-23）

已落地（commit `c847700`，本报告后另有 plan.sh 鉴权提示补丁）：

- 现场拉取 `pull-engines.sh`（钉 1.15.0、registry 可换、fail-closed）
- 出码 `qrgen.js`（`verification_url` → 灰度 PNG）
- `login.sh`（live）/ `firstboot-login`（目标机）统一 device flow + `authenticated` 判据
- `plan.sh` 调 `chat create --request`；本次补 `AUTH_REQUIRED` 识别

仍为 ⬜：模型真实返回样例与耗时、完整扫码后的凭据形态与权限、Ventoy 冷启动实机链路、目标机首启实机链路。
