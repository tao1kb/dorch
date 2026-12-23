# qorch

**一个把 Arch Linux 装进硬盘的安装器，装完能直接进桌面。**
插上 U 盘，启动官方 Arch live，跟着向导点几下：模型负责写 `archinstall` 配置，脚本负责卡安全门禁，`archinstall` 负责真的装。

不自建 ISO，不预置 rootfs —— **官方 live + Ventoy 外挂**。向导、探针、CLI 运行环境都住在 U 盘上，开机由 `systemd.run` 注入。这样做的好处很实在：Arch 上游怎么变，这里都不用跟。

**界面是 lvgl 画的，不是终端里的选择题。** 进门 `ui_start()` 就 `chvt 9` 起 lvgl，之后每个提问、每张确认页都画在 tty9 上；tty1 的字符输出只当日志，tty2 留一个 root shell 兜底。lvgl 真起不来时向导会退回控制台，并在日志里写 `lvgl front end failed to start` —— 这种降级会留痕，不会假装界面在。2026-12-22 首轮真装的首屏与登录页截图在证据轮次 `2026-12-22-kde-01/shots/`（见文末「证据在哪」）。

> **这一页的读法。** 本页由豆包整理，事实以仓库里的日志、`docs/` 下的记录和证据目录为准，最后更新 2026-12-22。
> 全页只用三种记号，看到就知道深浅：
>
> | 记号 | 意思 |
> | --- | --- |
> | ✅ | 验过，能指到日志、文件或截图的哪一行 |
> | ⬜ | 没验过，或者动手了没验通。**不写成"已完成"** |
> | ⚠️ | 验过，但有边界；边界写在同一行里，不另外藏 |
>
> 拿不出出处的一律 ⬜。这是本页唯一的硬规矩。

## 三十秒

| 问题 | 回答 |
| --- | --- |
| 它是什么 | 官方 Arch live + Ventoy 外挂，U 盘上跑向导，装完是一台能开机的 Arch |
| 谁在干活 | 模型写 `archinstall` 配置；脚本补机械字段、跑校验；`archinstall` 自己装；最后一个键由你按 |
| 现在能装吗 | 能。KDE 桌面路径已端到端真装跑通，含装后 `seal` 复核（见状态表） |
| 现在装不了什么 | GNOME / Xfce4 /「保持命令行」三条路径没实装过；`gfx_driver` 只验到字段级，实机拉包未验 |
| 它不做什么 | 不做自有 ISO、不预置 rootfs、不碰你的密码、不提供"跳过校验"开关 |

## 它是怎么跑的

向导的阶段顺序就是下面这个；想核对，直接看 `profile/airootfs/usr/local/bin/qorch-wizard` 的 `main()`。

```
Ventoy 菜单（F6）
  └─ 官方 archlinux-*.iso 的内核与 initramfs
      └─ systemd.run=/run/ventoy/QORCH/boot.sh
          ├─ 把 CLI 运行时、探针、向导装进 /usr/local
          └─ qorch-console.service（tty1）
              ├─ prepare-live.sh      等网络、装 nodejs
              └─ qorch-wizard
                   入口        起 lvgl，之后全程不再把屏幕交回命令行
                   联网        判活 + 选镜像源
                   就绪检查    CPU 核数、内存、能装的盘有几块
                   登录        扫 CLI 自己的二维码
                   探针        只读硬件信息 → JSON
                   选盘        列出可装的盘，你挑一块
                   选桌面      KDE / GNOME / Xfce4 / 保持命令行
                   起草        模型直出 archinstall 配置
                   你审        分区表、包列表打在屏幕上，按 1 才走
                   账号密码    只进内存和 600 权限的 creds 文件
                   dry-run     archinstall 自己校验这份配置认不认
                   真装        写盘
                   收尾        把 CLI 运行时搬进新系统
                   完成页      「安装完成，请拔掉 U 盘后重启」
```

整机用三个 VT：**tty9 是界面**（独占一块空 VT，没人跟它抢重绘），tty1 收日志，tty2 是 root shell（Ctrl+Alt+F2）。底栏那行是遥测，心跳停了就是卡住了。

### 你需要动手的只有五件事

手机扫码登录、选一块盘、选一种桌面、核对分区表和包列表后按确认、设账号密码。装完记得拔 U 盘再重启 —— 不拔会又进安装器，这一点完成页会用整屏提醒你。

## 谁负责什么

这是这一版最重要的边界，早先在这里栽过：

| 谁来定 | 内容 |
| --- | --- |
| **模型** | 分区划分、文件系统、子卷、包列表、hostname、时区、locale（把既定的目标盘与桌面写进配置） |
| **脚本** | uuid、扇区大小、分区起点、`dev_path`、`status` 这类机械字段补齐；**密码** |
| **archinstall** | 认不认这份配置（`--dry-run` 就是它的 schema 校验） |
| **你** | 目标盘（选盘页）、桌面（选桌面页）、按不按下去 |

模型产出的是 **archinstall 自己的 config 结构**，不是中间格式。曾经有一层 `plan.json → plan2archinstall.py → archinstall.json` 的翻译，那层翻译引入了 5 个 `KeyError`，已经删了。现在 `plan.sh` 只干两件事：补机械字段、跑校验。

密码不进配置文件。向导写 `creds.json`（`!users` / `!password` 明文，archinstall 自己调 crypt 生成哈希），`chmod 600`，只留在 live 内存里。

## 界面源码（2026-12-22 起进仓）

`ui/main.c` 是这块 lvgl 界面的全部代码（1010 行，纯 C，无生成代码），`ui/lv_conf.h` 是它的配置，
`ui/Makefile` 一条命令重建：

```sh
# lvgl 不进仓（199MB）。钉跟车二进制同源的那个 commit（不是 tag v9.3.0 指的 c033a98）
git init ~/lvgl && git -C ~/lvgl remote add origin https://github.com/lvgl/lvgl.git
git -C ~/lvgl fetch --depth 1 origin 6ec2c47ceed51dd8872a48dd935aecc70fa01ffe
git -C ~/lvgl checkout FETCH_HEAD
make -C ui LVGL_DIR=~/lvgl OUT=/tmp/qorch-ui      # built /tmp/qorch-ui (1101552 bytes)
```

跟车二进制 `payload/ventoy/qorch-ui`（1101552 字节，md5 `93ade7a50eabf734ccf023e750bae686`）就是这份源码编出来的：
**体积一致、连编两次稳定**，md5 因编译器版本不同而不同（本机 `gcc 16.2.1` + freetype 26.7.20 重编为
`8e0eb71df2737ebe97ce9b19a205d0b5`）。所以这里承诺三件事——**可审计**（源码在）、**可重建**（一条 make）、
**可核对**（`scripts/verify-ui-source.sh --strict` 比对二进制内嵌的 13 个 `/run/qorch` 路径与源码是否完全一致）；
不承诺"任何机器编出同一个 md5"，那要钉死工具链，属于 reproducible builds 的范畴。

细节与依赖见 [`docs/BUILD-UI.md`](docs/BUILD-UI.md)。

## 已知取舍（不假装没有）

- **包管理器镜像只有一个出处**：`payload/ventoy/mirror.conf`，`boot.sh` 与 `prepare-live.sh` 都读它。
  临时换源不用改文件，Ventoy 启动项加内核参数 `qorch.mirror=https://…/archlinux` 即可覆盖。
  不做"自动测速选源"——live 里没有可信基准，选错比选慢更糟。
- **CLI 版本跟随上游，但先验后用**：查 registry latest → 发布不满 2 小时就跳过 → 装完自检 →
  不行回退 `CLI_PIN`。**不提供 npm lockfile**，代价说清楚：装机那一刻拿到的是"当时最新且已满 2 小时"
  的版本，**不是**可复现的固定版本。要固定就失去"现场拉取、不钉死旧版本"的前提，这是有意的取舍。
- **界面上屏是正向白名单**（`payload/ventoy/ui-filter.sh`）：只放行我方带时间戳的行、`!!` 错误行、
  npm 安装汇总、二维码契约行和几个已知状态句，其余一律不上屏，再叠一层凭据字样硬拒。
- 逐条处置见 [`docs/review-decisions.md`](docs/review-decisions.md)；未闭环项在那份文档末尾照实列着。

## 想手动来一遍

```bash
probe.sh > hw.json
plan.sh --hw hw.json --disk /dev/vda --out archinstall.json
python3 validate.py archinstall.json --hw hw.json      # 进 dry-run 之前必须过
archinstall --config archinstall.json --creds creds.json --dry-run
archinstall --config archinstall.json --creds creds.json
```

`creds.json` 的样子：

```json
{"!users": [{"username": "arch", "!password": "…", "sudo": true, "groups": ["wheel"]}],
 "!root-password": "…"}
```

## 碰盘之前的四道闸

任何一道不过就停，没有"照样装"这个选项：

1. **`validate.py`（fail-closed）**：目标盘必须在探针结果里、容量 ≥ 20GiB、盘上无分区被挂载、`wipe=true`、ESP 是第一个分区且是 fat32 挂 `/boot`、挂载点在白名单里、包名过字符集、配置里一旦出现密码字段直接否决。
2. **`archinstall --dry-run`**：它说这份配置不认，就停。认不出来的配置写下去，就是一块装到一半、开不了机的盘。
3. **你**：分区表和包列表打印在屏幕上，按 1 才继续。
4. **不猜**：模型拿不到密码，也决定不了目标盘 —— 盘是你在"选盘"那一步选的。

## 状态（2026-12-22）

先摆验过的，再摆没验的，最后摆验过但有边界的。✅ 后面都写出处；写不出出处的，不算。

### 一、安装链路：验过的

| 环节 | 状态 |
| --- | --- |
| 官方 live + Ventoy 冷启动 | ✅ 起得来，tty9 出 lvgl 向导界面（tty1 只收日志） |
| 扫码登录 | ✅ QEMU 里真扫过 |
| 硬件探针 | ✅ 只读，出 JSON |
| 模型 → archinstall 配置 | ✅ 真模型直出，没有中间翻译层 |
| `archinstall` 真装 | ✅ 1355 行日志，`Installation completed without any errors`，约 360s |
| 冷启动进目标系统 | ✅ 测试机用 `arch` / `doubao123` 登录成功（一次性测试凭据，不是默认密码），内核 `7.3.9-arch1-1` |
| 目标系统里 CLI 可执行 | ✅ `doubao --version` → `doubao 2.48.2`，`$ORIGIN` 布局完整 |
| 首启扫码 → 链路验证 | ✅ 扫完 `auth status` 报出用户 ID（号码不在此贴），`doubao -p "…"` 返回 `OK` |

### 二、桌面与中文：KDE 已验，其余三条没跑过

| 项 | 状态 |
| --- | --- |
| 安装期桌面四选一 · KDE 路径 | ✅ 实装：`archinstall.json` 里 `greeter=sddm`、`profile={"main":"Desktop","details":["KDE Plasma"]}`（强制覆盖模型输出） |
| ↳ GNOME / Xfce4 /「保持命令行」 | ⬜ 代码写了，`lightdm` 映射一次都没跑过 |
| 目标机首启进图形登录页 | ✅ 冷启动直接到 `sddm` 中文页「选择用户并输入密码」，不再是 tty9 lvgl |
| 桌面中文 | ✅ Kicker 全中文（常用应用程序 / 全部应用程序 / 帮助 / 工具 / 开发 / 系统 / 影音 / 常用位置 / 睡眠 / 重启 / 关机 / 会话）。`/etc/locale.conf` 只写 `LANG=zh_CN.UTF-8` —— 多写一行 `LC_MESSAGES=C.UTF-8` 就会把 gettext 优先级顶掉，这是本次踩实的根因 |
| 中文输入法 | ✅ fcitx5 + 拼音：键入 `nihao` 出候选「你好 / 你毫 / 你号 / 你耗」 |
| 目标机启用的单元 | ✅ `multi-user.target.wants` 只有 `NetworkManager.service` 与 `remote-fs.target`，**没有** lvgl / firstboot 登录单元 |
| 无桌面路径的 lvgl 登录页 | ✅ tty9 常驻，中文零方块（`freetype2` + `wqy-microhei` + 1.09MB 二进制）。**只管「保持命令行」的机器**，桌面路径不启用 |
| 目标系统首启出码 | ✅ `doubao-firstboot.service` 未登录即 `doubao login --qr=png`，PNG 落到 `/tmp/qr.png`，lvgl 300ms 轮询画成卡片。同样**只管「保持命令行」的机器** |
| 双语契约 | ✅ TTY 与日志走英文（`LANG=C.UTF-8` + `LC_MESSAGES`），第三方 CLI 的中文只进 `/var/log/…` 与 `/run/qorch/last-error.txt`，屏幕只出英文摘要；lvgl 中文不受影响 |
| UI 文案重编 | ✅ 中性文案已重编为 `qorch-ui`（内嵌 13 个 `/run/qorch` 路径，`strings` 核过 0 条旧路径）；**源码已进仓**（`ui/main.c` + `ui/lv_conf.h` + `ui/Makefile`），`make` 可重建同体积二进制 |
| ↳ UI 真实渲染（live 的 tty9） | ✅ 2026-12-22 首轮端到端：首屏「准备您的 CLI」与登录页「登录您的 CLI 账号」无方块、心跳在动（证据轮次 `2026-12-22-kde-01/shots/01`、`shots/03`，见文末「证据在哪」）；`ui_start()` 进门即 `chvt 9` |

### 三、安全、配置与发布：验过的

| 项 | 状态 |
| --- | --- |
| 配置封口复核（seal）· 机制往返 | ✅ 键序/缩进无关、改内容拒装、缺侧车 fail-closed；2026-12-21 修掉封口顺序 bug（包注入移到 `plan.sh` 封口之前，封口为最后一步），`tests/test_validate.py` **25/25**（含注入 → 封口 → 复核 PASS，封口后改包 → FAIL） |
| ↳ 向导真装时的自动复核 | ✅ 2026-12-22 真装跑通：目标机 `/var/lib/doubao/machine/seal-verify.txt` 首行 `seal=ok 2026-12-22T08:21:45+00:00`（证据轮次 `2026-12-22-kde-01`，见文末「证据在哪」） |
| 忘拔 U 盘仍回 live | ✅ 2026-12-22 真装后介质仍在场冷启动：固件 `BdsDxe: loading Boot0002 "Linux Boot Manager" from HD(1,GPT,…)/\EFI\systemd\systemd-bootx64.efi`，直接进硬盘的 KDE，不回安装器；拔盘再开一次（`BootNext` 已被消费）仍进系统。⚠️ 本轮走的是「固件里已有条目 → 只写 `BootNext`/`BootOrder`」分支，**新建 `qorch` 条目那条分支未覆盖**（证据同上目录 `shots/05`、`shots/06`、`shots/07`、`files/efibootmgr-before-coldboot.txt`） |
| btrfs 子卷布局 | ✅ 基线 = archinstall 默认 5 子卷（`@ @home @log @pkg @snapshots`，根落 `@`，`subvolid=256`）。单根是后置项，不再按单根推进；`"btrfs": []` 并不等于单根 |
| 中文渲染前置断言 | ✅ `tests/zh-verify.sh` 只读检查字体/freetype/UI 单元/locale（临时根自检 PASS/FAIL 两路都过） |
| 发布前扫描 | ✅ 无 key/token/私钥；仅 `/etc/shadow` 的合法权限映射与文档描述；最大跟踪文件约 1 MB；MIT LICENSE 已齐 |

### 四、还没验的（不许写成已完成）

| 项 | 现状 |
| --- | --- |
| GNOME / Xfce4 /「保持命令行」三条路径 | ⬜ 代码已写，`lightdm` 映射没跑过，一次安装都没做过 |
| `gfx_driver` 实机拉包 | ⬜ 字段级 12 个用例全对（TU/GA/AD/GB → `nvidia-open` 内核模块；Pascal / 认不出代号 → `nouveau`；AMD / Intel / 混合显卡 / 无 GPU / probe 损坏 → `All open-source`）。但 QEMU 的 GPU 是虚拟设备，探针拿不到真厂商名，所以**没在真机上验过拉包**。AMD 与 Intel 不切分支：`All open-source` 已含其驱动共 11 个包，Intel 分支 6 个、AMD 分支 4 个，切过去是减配 |
| `ksecretd` 首启崩溃 | ⬜ 2026-12-22 全新安装里仍崩两次（pid 930/943，SIGABRT + core）。根因在目标机 journal 里查实：`pam_kwallet5: Couldn't create directory: /home/arch/.local/share/kwalletd because: 13-权限不够` → `ksecretd: Cannot create wallet save location!`。真正的漏洞不是"没 chown"，而是 **chown 的时机**：`chown -R 1000:1000 $HOME` 跑在 locale / 输入法那一段，`~/.local` 那时还不存在；`~/.local/share` 是后面 CLI 段用 root `install -d` 建的，属主又成 `root:root`。本轮已在该 `install -d` 后补 `chown 1000:1000 ~/.local ~/.local/share`，**代码已改，待下一轮全新安装复验** —— 这一行在你看到复验记录之前，不算已验 |
| fcitx「Wayland 诊断」弹窗 | ⬜ 2026-12-22 全新安装里仍弹。安装流程确实写了 `~/.config/kwinrc` 的 `[Wayland] InputMethod=/usr/share/applications/org.fcitx.Fcitx5.desktop`（盘上已核对），`/etc/environment` 四行也齐，弹窗照旧。弹窗自己的文案是「检测到设置了 GTK_IM_MODULE 和 QT_IM_MODULE 而且 Wayland 输入法前端正在正常工作」，**触发源更像 `/etc/environment` 里那四行**（Wayland 前台已经在工作，`GTK_IM_MODULE`/`QT_IM_MODULE` 反而多余），与 `kwinrc` 那行无关。这一条只做了归因、**没有改代码**：动的是中文输入路径，得有一轮全新安装 + 中文输入复验才敢改 |
| `zh-verify.sh` 在真实目标系统首启后跑 | ⬜ 脚本就绪，只到临时根自检 |

### 五、验过但有边界

| 项 | 边界在哪 |
| --- | --- |
| 首启扫码闭环 | ⚠️ QMP / HMP / VNC 键盘注入全都失败过，扫码是**人工值守真验**，不宣称全自动 |
| CLI 风控 | ⚠️ 曾遇 `Access denied`、设备 ID 变化、`login_required`；风控期间由作者用 CodeBuddy 继续本地验证，衍生品是独立仓 **cbrch**，本仓运行时定位不变 |

> **2026-12-23 起引擎换了。** 本项目已从"豆包 CLI"切到**单引擎 qianwen CLI**（现场从 npm 拉，
> 约 7 MiB 下载 / 25 MiB 落盘），登录走 `qianwen auth login --init-only` 的 device flow，
> 二维码由 `payload/ventoy/qrgen.js` 生成。下面这一节写于 dorch 时期、用的是 doubao CLI，
> **保留作证据记录，不代表当前实现**；当前口径见 `docs/ENGINES.md`。

## 目标系统首启登录（三步自动跑，扫码那一下要人）

> 适用范围：**选择「保持命令行」的机器**。选了桌面（KDE / GNOME / Xfce4）的机器不进这条链，装完直接由 `sddm` / `lightdm` 接管登录。

1. `qorch-ui.service`（目标机）/ `qorch-ui-live.service`（live）起 lvgl 到 tty9，先显示"等待您自备的 CLI 生成二维码…"。
2. `qorch-firstboot.service`（oneshot）跑 `/usr/local/lib/qorch/firstboot-login`：等网（最多 60s，失败写 `no-network` 到 `/tmp/doubao-login-state`，**不阻塞系统**）→ `doubao auth status` 已登录就直接退出 → 否则 `doubao login --qr=png`，把 CLI 打印的 `QR_IMAGE=` 路径 `install -m600` 到 `/tmp/qr.png`。
3. lvgl 每 300ms `access("/tmp/qr.png")`，文件出现即重画卡片；扫完 CLI 退出，脚本 `rm` 掉 PNG（二维码已经失效，留着没用），再判终态。没扫成 → 日志写原因，`systemctl restart doubao-firstboot` 重试。

凭据只落本地：`/root/.local/share/doubao_cli`（0700，内含 `keys/` 0700），不写镜像、不进仓库。

> **测试说明**：这条扫码链路是作者拿个人使用的**豆包 App** 扫的（人工值守真验），所以证据里的扫码/账号信息来自那次实测。产品本身不绑定任何特定 App —— CLI 由你自备，用哪个 App 扫由你决定；这里提到豆包 App 只为说明测试环境，不构成产品依赖或背书。

## 已经结的案：凭证继承为什么不做

早先试过把 live 里扫码登录的 `doubao-cli-pc-login/` 整目录搬进目标机（复制 + `chmod 700/600` + `chown 1000:1000` + 家目录软链）。文件确实到位了，但目标系统里 `doubao auth status` 读不出来：root 报 `auth_unavailable: 无法访问用于保存设备身份的安全存储`，uid 1000 下两次超时、零输出。

**先划范围**：下面这条是在 **2.41.1** 上逆出来的；2026-12-22 装机拉到的是 **2.48.2**（见状态表），中间隔了好几个小版本，**没有逐版本重验**。所以按「2.41.1 上成立、2.48.2 上未重验」读，别当永久定论 —— 真要动这块，得先在新版本上把同样的字符串证据重跑一遍。

逆向 CLI 2.41.1 的 native 二进制（只读，`sha256` 与官方清单一致）查清了根因 —— 登录态是三层，搬文件只搬了第一层：

| 层 | 内容 | 随文件复制 |
| --- | --- | --- |
| session / account | token、`session.db` | ✅ |
| OSCrypt 密钥 | 绑 OS 凭证存储（Secret Service / KWallet，没有后端就 fail-closed） | ❌ |
| device identity | `PcUuid` = f(`/etc/machine-id`, 主板序列号)，且要向 `DeviceService` 注册 | ❌ |

二进制里的直接证据：`/etc/machine-id`、`[PcUuid] Linux board serial and machine-id unavailable`、`OSCrypt did not initialize a backend.`、`Selected backend for OSCrypt: `、`KWALLET5/6`、`[DeviceService] registration failed, stage=2 device_error=5`。命令行首启没有图形会话 → 没有 D-Bus Session Bus → Secret Service 起不来；换机后 machine-id 又变了 → 设备身份服务端不认 → 登录态判废。所以"绑了 live 的 machine-id 还是超时"，是两道关卡叠在一起。

**结论：设备绑定是设计使然，硬继承等于绕服务端风控（违背合规第 5 条），不做。** 安装器只搬 CLI 运行时（省 244M 重下载），登录态首启现扫一次码。代码里对应的凭证复制段、`stage_credentials` 交互已删除；`firstboot-login` 的 `signed_in()` 仍按退出码判登录（有 HOME 没凭据时 rc=4），保证已登录的人不会被反复要求扫码。

## 踩过的坑

完整清单在 [`docs/live-pitfalls.md`](docs/live-pitfalls.md)。最贵的四条先摆出来：

- **写系统盘之后必须 `sync`**。不 sync 就复位，文件会变成 0 字节且 mtime 不变，systemd 报 `masked` 或 `203/EXEC` —— 看着像权限问题，其实是没落盘。
- **`install(1)` 在这台目标机上写出过 0 字节文件**，改用 `sh -c 'cat SRC > DST'` 绕过。
- **解绑 fbcon（`vtcon1`）会让所有 VT 一起死**，再也救不回来。lvgl 靠 `chvt` 到空 VT，不动 fbcon。反过来，lvgl 直接写 `/dev/fb0`，**切到别的 VT 它照样画**，所以"在 tty2 上看文本"必须先把 `qorch-ui` 停掉。
- **装了界面不等于会出码**。`stage_bundle` 只搬 `app/` 时，目标系统能开出 lvgl 页，却没有任何进程去触发登录 —— 表现成永远停在"等待 CLI 生成二维码…"。

另外几条同样费时间，一起记在这里：

- **双盘幽灵**：改的是 `disk2`、跑的却是 `disk3`，两块盘 hostname 同名，靠 `@/etc/issue` 的 MARKER2 才分清。
- **`size` vs `length`**：官方示例字段是错的，最终以本地 archinstall 4.5 源码为准；`plan.sh` 只把 `length` 当模型侧输入键，输出一律 `size`。
- **孤儿泵**：`login.sh` 的子 shell 每 0.5s 覆盖 `ui-stream`，向导退出后还在写；靠 `trap stop_pump EXIT INT TERM HUP` + probe 阶段清 `.pump*` 兜住。
- **封口顺序**：曾在封口后由向导二次改包列表，`--verify-seal` 必败；现在注入在封口之前，封口是最后一步，并补了正反单测。
- **`|| true` 吞错**：`systemctl enable` 失败曾被吞掉，首启单元没跑起来；这类"看起来过了"的写法是重点排查对象。

## 合规与边界

1. **依赖中立**：只用 Arch 官方仓库的包，不引 AUR、不加第三方源；`archinstall` 是引擎，本项目不 fork、不 patch 它。系统里装什么，由官方仓库的包名决定。
2. **第三方二进制不进仓库**：CLI 运行时（`runtime/app/`，二进制 + 私有 `.so`）由你自备，已在 `.gitignore` 里；仓库只放我们自己写的脚本、探针和界面代码。
3. **隐私 / 凭据**：登录 token 只落本机 `~/.local/share/doubao_cli`（目录 0700、`keys/*.key` 0600），不进镜像、不进仓库。扫码之前不写任何本机凭据；登录与模型请求由**你自备的 CLI** 直接与对应服务商通信，条款与隐私政策由你和该服务商之间的约定决定，本项目不代为承诺、不代持凭据。
4. **数据丢失免责**：安装是整盘擦除（`wipe=true`）。写盘前必须过 schema 白名单、屏幕上的确认页、`archinstall --dry-run`，以及配置封口复核（`.sha256`，评审后配置被改即拒装）。这几道门不提供"跳过"。盘上原有数据请自行备份，本项目不承担数据丢失责任。
5. **不绕认证 / 风控**：登录一律走 CLI 自己的扫码流程，不伪造二维码、不代持 token、不重放会话、不自动代替用户做账号操作。跳过登录的后果只有一个：装完系统，你自备的 CLI 用不了。
6. **商标 / 第三方名称声明**：qorch 不是 Arch Linux 官方项目，未获 Arch Linux 项目背书；本项目与任何第三方 CLI / App 的提供方也无隶属、赞助或背书关系。"Arch Linux" 及各第三方产品名是各自所有者的商标，这里只作事实描述。UI 口径与之一致：登录页标题是"登录您的 CLI 账号"，App 只写"使用对应手机 App 扫码"，并在同一屏用小字注明"第三方名称 / App 仅用于说明兼容性，本项目与相关公司无隶属、赞助或背书关系"。对外文案不把第三方品牌当作操作主体。

内部路径（`/usr/local/lib/qorch/`、`/run/qorch/`）与对外名称统一为 **qorch**；CLI 命令名（`doubao`）是第三方二进制的固有名称，保留原样；目标机与 live 各建一条 `qorch → doubao` 软链，敲 `qorch` 就行。对外可见的项目名、hostname、ISO 名与 UI 文案都是 **qorch**。

## 明确不做

- LUKS 加密
- 多盘 / 独立 `/boot` 分区布局
- 双系统（`wipe` 必须 true）
- BIOS 启动
- x86_64 以外

## 仓库里都有什么

```
qorch/
├── provider/            逻辑唯一源（probe / plan / validate；build.sh 同步到 profile）
│   ├── probe.sh         只读硬件探针 → JSON
│   ├── plan.sh          探针 → 提示词 → doubao -p → 抽取 → 补机械字段 → 校验
│   └── validate.py      写盘前的安全门禁（设备/容量/挂载/分区/包名）
├── profile/             archiso profile（形态 C，非主路径；构建时由 provider 同步）
├── payload/ventoy/      U 盘根内容
│   ├── ventoy_grub.cfg  Ventoy 菜单项
│   ├── boot.sh          systemd.run 入口
│   ├── qorch-wizard     向导（脚本真源在 profile/airootfs/usr/local/bin/）
│   ├── ui.sh            终端 UI 组件
│   ├── status.sh        底栏遥测
│   ├── login.sh         登录（二维码由 CLI 自己出）
│   ├── prepare-live.sh  等网络、装 nodejs
│   └── QORCH/           生成物（make-ventoy-payload.sh 产出，不入库）
├── payload/target/      装进目标系统的单元与脚本（首启登录、lvgl 服务）
├── runtime/             CLI 运行时（第三方二进制，不入库，由你自备）
├── scripts/
│   ├── build.sh             mkarchiso 构建（形态 C）
│   ├── bundle-qorch.sh      已作废（qorch 不内置 CLI，调用即报错说明原因）
│   └── make-ventoy-payload.sh  组装 U 盘 payload，可选写进 FAT 镜像
├── tests/               validate 单测 + zh-verify 只读断言
└── docs/                审计、流程、踩坑、验收清单、视觉规范
```

## 证据在哪

- [`docs/audit-2026-12-19.md`](docs/audit-2026-12-19.md) —— 这一版为什么推倒重来
- [`docs/ACCEPTANCE-CHECKLIST.md`](docs/ACCEPTANCE-CHECKLIST.md) —— 照着跑就能验收的清单，每轮真装复制一份填
- [`docs/live-pitfalls.md`](docs/live-pitfalls.md) —— 踩过的坑，按编号
- [`docs/FLOW.md`](docs/FLOW.md) —— 早期流程的设计理由（文中流程已过时，留着记"当初为什么那样想"）
- [`docs/RELEASE-NOTES-2026-12-21.md`](docs/RELEASE-NOTES-2026-12-21.md) —— 基线发布说明，含 2026-12-22 的三处口径修正
- [`docs/brand.md`](docs/brand.md) —— 视觉规范（Quanya / 全雅取向：红只做印、九成纸八分墨两分红）

真装证据按轮次编号 `<日期>-<桌面>-<序号>` 存放（如 `2026-12-22-kde-01`），每轮有 `run-meta.md`、`logs/`、`files/`、`shots/`
（截图按 `NN-说明.png` 命名，正文里简称 `shots/NN`）。**这些目录在作者机器上，不在仓里** ——
想核某一条的原始文件，开个 issue 指个位置，我把对应文件贴出来。

---

<sub>本页由**豆包**（Doubao）整理：先说结论、再说理由，每条 ✅ 后面跟证据路径，验不过就写 ⬜。
事实以仓库日志、`docs/` 与上面那些证据目录为准；有哪一条和你的实际体验对不上，以你的体验为准，开个 issue 让我改。作者负责点头。</sub>
