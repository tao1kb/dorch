# qorch 的 AI 引擎：只有一个，qoderclicn（Qoder CN CLI）

一句话：**qorch 不把 AI 运行时放进 U 盘；登录阶段现场拉取官方 `qoderclicn` 原生二进制并校验 sha256。**

## 为什么是 qoderclicn

qorch 对 AI 只有一处调用：`provider/plan.sh` 一次性非交互地把硬件探针 + 用户选择喂进去，
拿回一份 archinstall JSON。它不需要工具循环。qoderclicn 1.2.4 满足这条路径，而且：

- **原生 ELF 二进制**（Linux amd64，约 205 MiB 落盘），不依赖 node/npm；
- 支持 `-p "<prompt>" --output-format json` 非交互调用，直接复用扫码登录态；
- 登录是 device flow：`qoderclicn login` 打印授权 URL（含 `machine_token`，敏感），
  手机打开授权后 CLI 在 `<config>/.auth/user` 落登录态。

以前试过的 qianwen CLI / Qwen Code 已移除：qianwen 1.15.0 的 `chat create` 只认 API Key，
扫码只授权管理命令，不适合"只扫码不碰 key"的目标；Qwen Code 依赖 npm 树、体积大。

## 落地方式

- **不内置进 live**：镜像和 Ventoy payload 里都没有 CLI 运行时。
- **现场拉**：`payload/ventoy/pull-engines.sh`（`boot.sh` 装成 `/usr/local/bin/qorch-engines`），
  由 `qorch-wizard` / `login.sh` 触发，压缩包下载到 Ventoy 缓存或 tmpfs，解压到
  `/run/qorch/engines/qoder/qoderclicn`（tmpfs）。
  - 版本钉死 `1.2.4`；
    URL `https://static.qoder.com.cn/qoder-cli-cn/releases/1.2.4/qoderclicn-linux-x64.tar.gz`；
    sha256 `c5770d1d522213b2995ac7c04772bc92873863aa8383fa018bd8c588807119fa`。
  - 下载 → sha256 → 解压 → `--version` 检查，任一步失败 fail-closed。
  - **复用缓存（省带宽）**：安装包优先复用 Ventoy 数据盘缓存
    `/run/ventoy/QORCH/cache/qoderclicn-linux-x64-1.2.4.tar.gz`（`QORCH_CACHE_DIR` 可覆盖）。
    仅当缓存目录可写且剩余空间 ≥ 100 MiB 时启用；先下到 `.part`，sha256 通过后才改名落缓存，
    每次复用前重新校验 sha256；缓存损坏就删掉重下，旧版本缓存清掉；空间不够自动退回 tmpfs。
    缓存里只有官方二进制压缩包，不含任何登录凭据。本地 HTTP 单测已覆盖首次存缓存、
    缓存命中（死端口也不联网）、坏缓存重下、不可用回落 tmpfs；真 Ventoy 盘场景待实机复验。
  - **下载透明度**：`pull-engines.sh` 用 HEAD `Content-Length`（或 1 字节 Range 的
    `Content-Range`）取总量，每秒按已落盘字节算速度与 ETA，把
    `已下/总量 · 速度 · 剩约 N 秒` 写进 `/run/qorch/cli-status.txt` 与 `ui-stream`；
    校验/解压/可执行检查各有阶段状态；失败报已下大小与日志路径，不静默跳过。
  - 生成 `/usr/local/bin/qoderclicn` 包装器：统一 `HOME=/root`、`NO_BROWSER=true`、
    `XDG_RUNTIME_DIR=/run/qoder-runtime`、`--config-dir ${QODER_CFG:-/run/qoder-cn}`。
- **出码**：`qoderclicn login` 的输出（URL 含敏感 token）只进 tmpfs 0600 临时文件，不写日志；
  URL 交给 `qrencode -t PNG32` 生成 `/tmp/qr.png`，lvgl 全屏显示。
  不再需要 node / qrgen.js。
- **认证判据**：先等 `qoderclicn login` 自然退出释放凭据锁，再检查 `<QODER_CFG>/.auth/user` 非空且
  `qoderclicn status --output json` 返回 `logged_in:true`；不只看文件存在。
  live 的配置目录是 `/run/qoder-cn`（tmpfs，0700）。
- **登录配置复用（2026-12-23 起）**：用户在 live 亲手扫码登录后，`stage_bundle` 把
  `/run/qoder-cn` 复制到目标用户 `/home/arch/.qoder-cn`（`chmod -R go-rwx`、家目录收口 chown 给 arch；
  不含 `tmp/`、`logs/`、`.auth/.credential-transaction`），目标机 `qodercn` / `qodercn-web`
  可直接沿用同一账号，不必再扫一次码。每条路径都会核对 `.auth/user` 非空，复制过程不打印内容、
  不写日志、不写 Ventoy 盘。2026-12-23 QEMU 全新安装复验：目标机 `qodercn status --output json`
  返回 `logged_in:true`（`auth_source=local`、`login_method=browser`），免二次扫码；
  若以后失效，`firstboot-login` 的 `status logged_in:true` 检查会失败并照旧出码。
- **模型调用**：`plan.sh` 调
  `qoderclicn -p "$PROMPT" --output-format json --max-turns 30 --no-session-persistence --tools "" --permission-mode default --settings ...`，
  输出 envelope 为 `{"type":"result","is_error":...,"structured_output"/"result":...}`。
- **搬进目标机**：`stage_bundle` 把 live 里那份 `qoderclicn` 二进制拷到 `/opt/qoder-cli/qoderclicn`，
  并安装 `/usr/local/bin/qoderclicn` 壳（`payload/ventoy/qoderclicn-shim`）以及 `qodercn`、`qorch-cli`
  两个别名。壳优先 exec `/opt/qoder-cli`，缺失时按同一钉死版本 URL + sha256 按需下载。
  登录配置按上一条复制到目标用户家目录，CLI 进系统即可用，不用再下载、也不用再扫码
  （2026-12-23 全新安装复验 `logged_in:true`）。
- **Qoder 网页/手机入口**：安装 `/usr/local/bin/qodercn-web`（源 `payload/target/qodercn-web`），
  在终端里 exec `qodercn remote-control --directory "$HOME"`，按屏幕上的配对二维码/链接配对后，
  在 `https://qoder.cn/agents` 用同一账号继续使用 Qoder Agent。桌面路径另建
  「Qoder CLI」与「Qoder 网页 / 手机远程」两个菜单项和桌面图标，并把用法写进
  `/var/lib/qorch/machine/SUMMARY.md`。**不自动启动** remote-control 守护进程（远程执行入口
  必须由用户主动打开并在终端看到配对码）；remote-control 本身不依赖浏览器，也不额外预装浏览器包。
- **默认中文**：`qoderclicn 1.2.4` 在未设置 `ui.language` 时强制英文（不看 `LANG`）。
  live 的 `boot.sh` 与目标机 `stage_bundle` 写入 `~/.qoder-cn/settings.json` 的
  `ui.language=zh-CN`（合并保留其它字段，不覆盖用户显式语言）；无桌面首启的
  `firstboot-login` 也会兜底创建。隔离 HOME 实测交互 TUI 为中文。
- **目标机首启出码**：`payload/target/firstboot-login` 调目标机的 `qoderclicn login`，
  `qrencode` 画 `/tmp/qr.png`，`qorch-ui` 常驻轮询显示。仅用于「保持命令行」路径；
  桌面路径不启用 qorch-ui/firstboot 单元。若已复制的登录配置有效，`signed_in()` 会直接判已登录。
- **依赖**：live 侧装 `qrencode`、`freetype2`（`prepare-live.sh`；镜像 profile 也含两者）。
  不再需要 `nodejs`/`npm`。
  - **下载透明度**：`prepare-live.sh` 对 `/var/lib/pacman/sync`（源索引）和
    `/var/cache/pacman/pkg`（依赖包）做目录快照，每秒算新增/变化字节，结合镜像
    `Content-Length` 与 pacman 的 `Total Download Size:` 显示
    `同步软件源索引 / 解析依赖 / 下载依赖 / 安装依赖` 各阶段的 已下/总量 · 速度 · ETA，
    写进 `cli-status.txt`、`ui-stream` 和 `prepare.log`。
- **安装阶段透明度**：`stage_install` 从 pacman 每批 `Total Download Size` 与
  `Total ( n/total) xxx MiB` 算本批已下字节、EWMA 速度与剩余时间，写到进度页：
  `第 N 批 · 这一批 x/y 个 · 累计 z 个已装完 · 本批下载 X/697 MB · N MB/s · 已用 mm:ss · 剩约 …`。
  lvgl 进度页/准备页同时刷新状态行与日志瀑布流（200ms），状态行自动换行；
  准备页标题/副标题/步骤来自向导写入的 `ui-title/ui-sub/ui-step`。

## 凭据与隐私

- 用户自己扫码；仓库/脚本不预置、不读取、不打印凭据与授权 URL。
- `machine_token` / `challenge` / `client_id` / 任意 URL 在向导瀑布流与 `ui-filter.sh` 里被硬拒。
- 登录输出临时文件 0600、tmpfs、无 `.log` 后缀，退出清理；授权 URL 从不写日志、不写 Ventoy 盘。
- `/run/qoder-cn`、`/run/qoder-runtime` 0750/0700（运行时显式 `chmod 700`）。
- 目标机 `/home/arch/.qoder-cn` 0700、`go-rwx`，属主 arch；只由 live 登录后的配置复制而来，
  不打印文件内容、不进日志、不进 Ventoy 缓存目录（缓存目录只有官方安装包压缩包）。

## 已知限制 / 待验（照实写）

- ✅ 真实登录 → `-p` 模型返回 → archinstall JSON（2026-12-23 QEMU live 实测：扫码后 `--max-turns 30` 的 plan 成功，校验门禁全 PASS；真机冷启动仍待复验）。
- ⬜ 目标机首启二维码实机/VM 复验（「保持命令行」路径）。
- ✅ 全新安装后目标机直接用复制的 `/home/arch/.qoder-cn` 跑 `qodercn`（无需二次扫码）：
  2026-12-23 QEMU 目标机 `qodercn status --output json` 返回 `logged_in:true`；
  `qodercn-web` 的 remote-control 实际配对与远程执行仍 ⬜。
- ⬜ 新 payload 全新安装后目标机 `qodercn` 交互界面中文实机复验（隔离 HOME 已实测
  `ui.language=zh-CN` 生效；现有目标机配置尚未重新安装）。
- ⬜ 首次联网仍必须下载约 91.6 MB 的 `qoderclicn`（解压约 205 MiB），离线首次装机不可用；
  同一张 Ventoy 盘第二次安装且盘上剩 ≥100 MiB 时走缓存复用（本地 HTTP 单测通过，真盘待复验）。
- `qoderclicn remote-control` 已通过手动入口 `qodercn-web` 接好（不自动启动、不常驻）；
  配对后网页/手机端使用 `https://qoder.cn/agents`。实际配对与远程执行未复验。
