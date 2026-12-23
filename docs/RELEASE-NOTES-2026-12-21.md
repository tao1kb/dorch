# dorch Release Notes — 2026-12-21（baseline `dorch-baseline-2026-12-21`）

> **口径修正（2026-12-22）**：下文「未闭环」里**「安装期凭证继承」一条已结案并作废**——
> 不再尝试继承，改为首启现扫码。根因（逆向 CLI 2.41.1 native 二进制查实）：登录态 =
> session/account + OSCrypt 密钥（绑 keyring/SecretService）+ device identity（`PcUuid` 由
> `/etc/machine-id` + 主板序列号派生，且向 `DeviceService` 注册）。换机后两项都失效，
> 复制文件没用；硬搬 machine-id 属绕风控（违背 README 合规第 5 条），不做。
> 代码已删凭证复制段与 `stage_credentials` 交互，只搬 CLI 运行时。全文其余部分原样保留，
> 该条仅作历史记录。详见 README「已经结的案：凭证继承为什么不做」。
>
> **口径修正（2026-12-22，二）**：下文「未闭环」里**「忘拔 U 盘仍回 live」一条已修且已真机验过**。
> 根因（静态查实）：完成页调用的是 `prefer_disk_boot`，它挑不到 EFI 项时只 `warn`、不建项；
> 真正含 `efibootmgr -c` 建项 + BootOrder 逻辑的 `stage_boot_installed` 是**从未被调用的孤儿函数**
> ——所以两轮实测都回 live。`f4ec532` 已把建项 + BootOrder 逻辑合入 `prefer_disk_boot` 并删除孤儿函数。
> **2026-12-22 真装验过**：介质全在场冷启动，固件 `BdsDxe: loading Boot0002 "Linux Boot Manager" from
> HD(1,GPT,…)` → 直接进硬盘 KDE，拔盘再开仍进系统。⚠️ 仅覆盖「固件已有条目 → 写 BootNext/BootOrder」
> 分支，新建 `dorch` 条目分支未覆盖。证据见 `docs/ACCEPTANCE-CHECKLIST.md` C 节。原文「实测未生效」保留作历史。
>
> **口径修正（2026-12-22，三）**：2026-12-22 首轮端到端真装（HEAD `f4ec532`，证据
> `~/darch-work/dorch-verify/2026-12-22-kde-01/`）结果：
> ① **A 节向导端到端 + seal 自动复核已验**——目标机 `/var/lib/doubao/machine/seal-verify.txt`
> 首行 `seal=ok 2026-12-22T08:21:45+00:00`，machine 五件齐全；UI 真机 tty 渲染已验（无方块、心跳在动）。
> ② **`ksecretd` 首启崩溃本轮仍崩两次**（pid 930/943，SIGABRT+core），真因是 **chown 时机**：
> `stage_bundle` 里 `chown -R 1000:1000 $HOME` 跑时 `~/.local` 还不存在，随后 CLI 段 root `install -d`
> 又把它建成 root:root。`45eae97` 已在该 `install -d` 后补 `chown 1000:1000 ~/.local ~/.local/share`，
> **代码已改、待下一轮全新安装复验**（本行不得算已验）。③ **fcitx「Wayland 诊断」弹窗本轮仍弹**，
> 只做归因（触发源更像 `/etc/environment` 的 `GTK_IM_MODULE`/`QT_IM_MODULE`，与 kwinrc 无关），
> **未改代码**——改的是中文输入路径，须真装+中文复验后才敢动。详见 README 状态表与验收清单。

## 定位

dorch 是 CLI 驱动的 Arch Linux 轻量安装器（独立单入口轨）：官方 live + Ventoy 外挂，
不做自有 ISO，不预置 rootfs。本版为**诚实可发布基线**，不宣称全通。

## 本版新增：安装期桌面四选一（2026-12-21 晚）

安装向导从 12 步扩到 13 步，在第 ④ 步选盘之后插入「桌面」：KDE Plasma（默认）/ GNOME / Xfce4 / 保持命令行。
选了桌面就强制覆盖模型给出的 `profile_config`（`greeter` KDE→`sddm`、GNOME·Xfce4→`lightdm`），
并把输入法环境变量、中文环境、`~/.config/kwinrc` 的 Wayland 输入法前端一并写进目标机；
目标机不再 enable lvgl 首启单元。装完、重启前问一次「CLI 凭证留还是清」。

**KDE 路径已实装并冷启动验证**（证据包 `~/darch-work/dorch-verify/2026-12-21-kde-fresh-install/`，
含 `run-meta.md` 与 9 张截图）：

- 冷启动直接进 `sddm` 中文登录页，不再是 tty9 lvgl。
- 登录后 KDE Plasma（Wayland）全中文，无方块。
- fcitx5 拼音可用（`nihao` → 你好 / 你毫 / 你号 / 你耗）。
- `multi-user.target.wants` 只剩 `NetworkManager.service`、`remote-fs.target`。
- 安装耗时取自目标盘 `pacman.log`：`11:28:13Z → 11:36:17Z`（UTC），**8 分 04 秒**，778 条 `[ALPM] installed`。
- 修掉 `ksecretd` 首启崩溃：`~/.local`、`~/.local/share` 由安装器以 root 建出，
  `libKF6WalletBackend` 建不了 `~/.local/share/kwalletd` 直接 qFatal；改为整家目录 `chown -R 1000:1000`。

## 已验（附证据口径）

- 官方 live + Ventoy 冷启动，tty1 出向导。
- 模型直出 archinstall 配置；引擎级真装 1355 行日志、`Installation completed without any errors`。
- 冷启动进目标系统、`arch` 用户登录成功。
- 目标系统首启主动出码、手机扫码、`doubao -p` 模型链路返回 `OK`（人工值守）。
- tty9 lvgl 中文零方块（`freetype2` + `wqy-microhei`）——**仅「保持命令行」的机器**；桌面路径改由 `sddm`/`lightdm` 接管。
- 配置封口机制：键序/缩进无关、改内容拒装、缺侧车 fail-closed。
- 2026-12-21 修复封口顺序 bug：包注入移到封口前，封口为最终一步；
  `test_validate.py` **25/25**（含注入→封口→复核 PASS、封口后改包→FAIL）。
- `tests/zh-verify.sh` 只读断言齐备（临时根 PASS/FAIL 两路自检通过）。
- 发布前扫描：无 key/token/私钥；MIT LICENSE 已齐；最大跟踪文件约 1 MB。

## 未闭环（不得宣称已完成）

- **GNOME / Xfce4 / 「保持命令行」三条路径一次都没实装过**（代码已写，`lightdm` 映射未跑）。
- ~~**安装期凭证继承——目前不成立，首启仍需登录一次**~~ **【2026-12-22 已结案：不做继承，
  首启现扫码；根因见本文顶部口径修正。以下为当时记录，保留作历史】**。上一版根本没搬（探的 `.config/doubao_cli` 不存在）。
  落点已查清：`~/.local/share/doubao_cli/doubao-cli-pc-login/`（`account`/`device`/`generation` + `<用户ID>/`），
  该路径不吃 `$HOME`、不吃 `XDG_DATA_HOME`、不走 keyring。
  2026-12-21 第二轮全新安装实测：凭证**确实被复制进目标机**（`/opt/doubao-cli/data/doubao_cli/doubao-cli-pc-login/`，
  属主 1000:1000、目录 700、文件 600），但目标系统里读不出来——
  root 下 `doubao auth status` 报 `auth_unavailable: 无法访问用于保存设备身份的安全存储`（rc=1）；
  uid 1000 下 15s、25s 两次均超时且零输出（rc=124）；把 live 的 `/etc/machine-id` 绑进去后仍然超时。
  对照：live 里同一命令秒回「登录成功」。结论：**复制文件 ≠ 登录态可用**，根因指向 `data/doubao_cli/keys/`
  这个“设备身份安全存储”，待查。清除分支同样未实机验。
  本版同时修掉两个真 bug：凭证若建成家目录**真目录**会让 `/usr/local/bin/doubao` 跳过软链、`app/current`
  丢失（`lstat ENOENT`），现改落 `$CLIOPT/data/doubao_cli/` 且家目录只保留软链；清除分支原本 `rm -rf`
  整个数据目录会连 `app/` 一起删掉，现只删登录态子树。**该修法尚未在全新安装里回归。**
- **seal 真装自动复核**仍 ⬜：本次 KDE 安装的盘上 `/var/lib/doubao/machine/` 只有 SUMMARY / archinstall / probe / cli-version，
  **没有 `seal-verify.txt`**——该段代码比这次用的载荷晚，不能算通过。
  【2026-12-22 已验，见顶部口径修正三：`seal=ok 2026-12-22T08:21:45+00:00`；本条保留作历史】
- **`ksecretd` 修法与 `kwinrc` 写入**两条，在测试盘上是「改代码 + 手工修盘」拼出的结论，全新安装未复跑。
  【2026-12-22 更新：全新安装复跑 ksecretd 仍崩两次，真因是 chown 时机，`45eae97` 已改、待复验；见顶部口径修正三】
- **fcitx「Wayland 诊断」弹窗**：手写 `kwinrc` 后本轮未再弹（含 +30s 延时确认），但未在安装流程里复验。
  【2026-12-22 更新：全新安装仍弹，只归因未改代码；见顶部口径修正三】
- **「忘拔 U 盘」仍会回到 live**：完成页已写「安装完成，请拔掉 U 盘后重启」，
  `prefer_disk_boot`（找不到 EFI 项就 `efibootmgr -c` 建项 → BootOrder 硬盘优先 → 设 BootNext）
  与 `reboot-to-target.sh` 都已写，但 2026-12-21 两轮全新安装重启后都仍进 Ventoy live（`03/13 开始之前`），
  **该机制实测未生效**。装完请人工拔盘。
  【2026-12-22 已验，见顶部口径修正二：真装冷启动直接进硬盘 KDE；仅覆盖「已有条目→写 BootNext」分支。本条保留作历史】
- 安装屏的包数/剩余时间**只认 pacman 每批 `Total Download Size`**；`pacman --print` 预算全程会偏高 36%，已弃用。

- 向导**全流程真装**中的自动 `--verify-seal` 尚未端到端验收；seal 机制仅单元/往返验证。
  【2026-12-22 已验，见顶部口径修正三】
- 真实目标系统上的 `zh-verify.sh` 尚未跑（脚本就绪，待首启后复跑）。
- UI 文案源码已改中性（“准备您的 CLI”），并**重编为 `dorch-ui`**（内嵌 13 个 `/run/dorch` 路径）；⬜ 真机 tty 渲染未验。
  【2026-12-22 已验：无方块、心跳在动；见顶部口径修正三】
- 首启扫码为**人工值守真验**，QMP/HMP/VNC 键盘注入均未成功。
- live 内尚未全程使用 lvgl（当前 live 为字符向导 + 扫码时 `chvt 9`）。

## 已知限制 / 血泪

双盘幽灵（disk2/disk3 靠 MARKER2 才分清）、`size` vs `length`（以本地 archinstall 4.5 源码为准）、
孤儿泵每 0.5s 覆盖 ui-stream、封口后改包致 seal 失效、`|| true` 吞掉 `systemctl enable` 失败、
扫码人工值守、CLI 风控 `Access denied`/`login_required`。

风控期间由作者用 CodeBuddy 继续本地验证，衍生品为独立仓 **cbrch**；本仓运行时定位不变。

## 合规

六条合规、无隶属/无背书声明见 `README.md` 的「合规与边界」一节（按小节名指，不按行号：README 改版后行号会漂）。对外文案中性，第三方名称仅作事实描述；
内部路径与 CLI 命令名保留为内部约定。
