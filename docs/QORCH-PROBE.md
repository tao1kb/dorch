# QORCH 探针报告（qoderclicn 1.2.4）

写于 2026-12-23。范围：只读探针，使用隔离临时 HOME / config 目录，未使用、未读取任何真实账号凭据。
没有替用户扫码，所以「真实登录后的模型调用」与「首启出码」标 ⬜。

结论先行：**二进制下载/校验、无凭据状态、device flow URL 输出、非交互调用参数面均成立**；
真实登录态下的模型返回与完整装机链路需要用户扫码后复验。

## 1. 二进制与来源

| 项 | 实测 |
|---|---|
| 本机二进制 | `/home/arch/.local/bin/qoderclicn` → `/home/arch/.qoder-cn/bin/qoderclicn/qoderclicn-1.2.4` |
| 类型 | Linux amd64 原生 ELF，约 205 MiB，不依赖 node/npm |
| 版本 | `1.2.4`（`qoderclicn --version`） |
| 清单 | `https://static.qoder.com.cn/qoder-cli-cn/channels/manifest.json` latest `1.2.4` |
| 下载 URL | `https://static.qoder.com.cn/qoder-cli-cn/releases/1.2.4/qoderclicn-linux-x64.tar.gz` |
| sha256 | `c5770d1d522213b2995ac7c04772bc92873863aa8383fa018bd8c588807119fa` |
| 默认配置 | `$HOME/.qoder-cn`（创建 `.auth/machine_id`、`.auth/.credential-transaction`、`tmp`、`logs`） |

## 2. 无凭据状态与登录

隔离配置目录下：

- `qoderclicn status --output json`：rc=0，`{"logged_in": false, "version": "1.2.4", "allow_byok": 0}`。
- `printf 'y\n' | qoderclicn --config-dir <隔离目录> login`（`NO_BROWSER=true`）：
  打印 `Starting browser login...`，随后输出 `https://qoder.cn/device/selectAccounts?...` 授权 URL
  （含敏感 `machine_token`，**不写入本报告/日志**），然后等待授权。
- 授权 URL 输出到临时 0600 文件，由 `grep -aoE 'https?://...' | grep '/device'` 提取，
  `qrencode -t PNG32 -o ... -s 8 -m 4 -l M "$url"` 生成 296×296 RGBA PNG。
- 落盘观察：隔离目录下生成 `.auth/machine_id`、`.auth/.credential-transaction`、
  `.bin/runtime-info-linux-x64-*`、`umid-cache.json`；日志/输出未打印敏感 URL 内容。
- ⬜ 完整扫码后 `<config>/.auth/user` 的具体内容/权限形态未在本探针复验；
  qorch 沿用 qArch 的判据 `[ -s "$QODER_CFG/.auth/user" ]`（外加可选 `QODERCN_PERSONAL_ACCESS_TOKEN`）。

## 3. 非交互调用参数面（无凭据探针）

在隔离配置目录下探测，接受以下参数组合：

```
qoderclicn -p "$PROMPT" --output-format json --max-turns 30 --no-session-persistence \
  --tools "" --permission-mode default --settings "$SETTINGS" [--model "$MODEL"]
```

（`--max-turns` 不在 `--help` 列表里但被接受。）

未登录时：rc=1，stderr `Not logged in · Please run /login`，stdout 空。
`plan.sh` 据此识别未登录并明确报错。

预期输出 envelope（已验证解析逻辑）：

```json
{"type":"result","subtype":"success","is_error":false,"session_id":"...","permission_denials":[],"result":"..."}
```

可能含 `structured_output`；错误时 `is_error:true` 并带 `error` 或 `subtype`。

`SETTINGS` 使用 qArch 同款保守配置：
`{"permissions":{"trustDirectories":["/run/qorch","/run/qoder-cn"]},"general":{"enableAutoUpdate":false},"privacy":{"usageStatisticsEnabled":false},"aiCodeStatistics":{"enabled":false},"ui":{"showHomeDirectoryWarning":false}}`。

⬜ 真实登录后的模型返回内容、耗时、structured_output 是否出现、配额/风控行为，
需要用户本人扫码后才能验证。

## 4. 命令面备注

- 认证只走 `qoderclicn login`（device flow）；`chat create` 的 API Key 路线不属于 qorch 目标。
- `qoderclicn remote-control --help` 是远程控制守护进程（`--name/--spawn/--capacity/--directory/--verbose`），
  与安装/起草方案无关；qorch 不自动启动它，仅提供目标机手动入口 `qodercn-web`
  （终端里 exec `qodercn remote-control --directory "$HOME"`，配对后配合 `https://qoder.cn/agents`）。

## 5. 环境依赖与 qorch 落地

| 项 | qorch 处理 |
|---|---|
| node/npm | 不需要 |
| 下载/校验 | `pull-engines.sh` 钉 1.2.4 + sha256，fail-closed |
| 出码 | `qrencode -t PNG32`；live 由 `prepare-live.sh` 装 qrencode/freetype2 |
| 登录隔离 | live `QODER_CFG=/run/qoder-cn`、运行时 `/run/qoder-runtime`，0700，tmpfs |
| 目标机 | `/opt/qoder-cli/qoderclicn` 随安装搬运；`/usr/local/bin/qoderclicn` 壳按需补下载；`qodercn`/`qorch-cli` 别名与 `qodercn-web` 入口；`~/.qoder-cn/settings.json` 默认 `ui.language=zh-CN` |
| 目标机登录 | 安装收尾把 live `/run/qoder-cn` 复制到 `/home/arch/.qoder-cn`（0700）；「保持命令行」路径若 `status` 未登录仍由 `firstboot-login` 扫码出码 |

后续进展（2026-12-23）：真实登录后的 `-p` 输出、完整 installer 与目标机免二次扫码复用已在 QEMU 验证
（`logged_in:true`），详见 `ENGINES.md`；目标机「保持命令行」首启扫码与 `qodercn-web` 配对仍 ⬜。
