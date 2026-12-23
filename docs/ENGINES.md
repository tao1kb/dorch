# qorch 的 AI 引擎：只有一个，qianwen CLI

一句话：**qorch 不带任何 AI 运行时进 U 盘，登录阶段现场从 npm 拉 `@qianwenai/qianwen-cli`。**

## 为什么只剩一个

原本考虑过三个（Qoder CN、Qwen Code、qianwen），实测体积差得很远：

| 引擎 | 下载 | 落盘 | 包数 | 能否满足 qorch 的用途 |
|---|---|---|---|---|
| Qoder CN 1.2.3（原生二进制） | 92 MiB | 204 MiB | 1 | 能，但重 |
| Qwen Code 0.31.0 | 51 MiB | 313 MiB | 18 | 能，但重；且 `qwen-oauth` 免费层已停（付费墙 `paywallScene=cli`） |
| **qianwen CLI 1.15.0** | **约 7 MiB** | **约 25 MiB** | **44** | **够用** |

qorch 对 AI 只有一处调用：`provider/plan.sh` 一次性非交互地把硬件探针 + 用户选择喂进去，
拿回一份 archinstall JSON。它不需要读文件、改代码、跑命令的工具循环 —— 那些是 agent 的事，
qianwen CLI 不做，qorch 也不需要。

结论因此收敛到单引擎：Qoder CN 与 Qwen Code 的额外能力在 qorch 里用不上，
却要付 8–12 倍的体积。

## 落地方式

- **不内置**：镜像和 Ventoy payload 里没有 CLI 运行时（`scripts/bundle-qorch.sh` 已作废，
  调用即报错说明原因）。
- **现场拉**：`payload/ventoy/pull-engines.sh`，登录前由 `qorch-wizard` / `login.sh` 触发，
  装到 `/run/qorch/engines/qianwen`（tmpfs，退出即散）。
  - npm registry 走 `QORCH_NPM_REGISTRY`（默认 `https://registry.npmmirror.com`），
    内核参数 `qorch.npm=` 可覆盖。
  - 钉版本 `1.15.0`，失败即 fail-closed，不装作"登录可用"。
- **出码**：qianwen 只给 `verification_url`（JSON），不出 PNG。
  `payload/ventoy/qrgen.js` 用它依赖树里的 `qrcode-generator` 出矩阵、node zlib 手写灰度 PNG，
  lvgl 全屏显示，手机扫那一屏。
- **认证判据**：只认 `qianwen auth status --format json` 的 `authenticated` 字段
  （官方文档明确不要用退出码）；有 `QIANWEN_API_KEY` / `DASHSCOPE_API_KEY` 时直接视为已登录。
- **搬进目标机**：`stage_bundle` 把 live 里那份 `node_modules`（约 25 MiB）拷到
  `/opt/qianwen-cli`，首次运行不重下；**登录态不搬**（凭据绑钥匙串/机器，首启自己 `auth login`）。
- **目标机首启出码**：`payload/target/firstboot-login` 同一套逻辑，写 `/tmp/qr.png`，
  `qorch-ui` 常驻轮询画出来。

## 已知限制（照实写）

- ⬜ 真机 Ventoy 冷启动 → 扫码 → 出计划 → 真装，这条链还没在 qorch 上跑过一遍。
- ⬜ `login.sh` 里 `--complete` 后台轮询与 `auth status` 查询是否会在同一 config 目录上打架，
  需实机确认。
- ⬜ 首次登录必须联网（约 7 MiB），离线装机不可用；这是"不内置"的直接代价。
- ⬜ qianwen 不是 agent：装完系统后想让它帮你干活，需要另外装 Qwen Code 或别的 agent，
  qorch 不承诺替代。
