# qorch

> 发布分支：[`tao1kb/dorch` → `qoder`](https://github.com/tao1kb/dorch/tree/qoder)。qorch 是从 dorch 派生的 Qoder CN 版本，保持独立 git 历史，不合并上游 `master` / `cbrch`。

**把 Arch Linux 装进硬盘，装完直接是中文桌面。一个成品包、四步走完，要你动手的只有五件事。**

qorch 不自建 ISO、不预置 rootfs：官方 Arch live 原样启动，向导、探针和 `archinstall` 配置以 Ventoy 外挂的形式住在 U 盘上。每个问题、每张确认页都画在屏幕上（lvgl 界面，不是终端选择题）；你只需要扫码、选盘、选桌面、核对确认页、设密码，其余交给模型与脚本。

- **装起来省事**：成品包解压到 Ventoy 数据盘根目录，开机按 F6 选中，跟着中文界面点几下。
- **装完就能用**：中文桌面（KDE / GNOME / Xfce4）+ fcitx5 拼音 + `qoderclicn` 登录态一起就位，免二次下载、免二次扫码。
- **跟着上游走**：不自建 ISO；Arch 月度新 ISO 来了，重跑一条命令换菜单即可。

**直接下载成品包**：[Releases 最新版](https://github.com/tao1kb/dorch/releases/latest) → `qorch-ventoy-<版本>-with-iso.tar.gz`（约 1.3 GiB，官方 live ISO 已打在内；不想带 ISO 就下 `qorch-ventoy-<版本>.tar.gz`，约 0.6 MB）。

## 怎么用

一张 U 盘、一个成品包、四步装完。下面以成品包为范例。

![qorch 怎么用：01 做一个成品包 → 02 启动进向导 → 03 跟着向导做 → 04 装完重启之后](docs/images/usage-flow.svg)

### 1. 做一张 Ventoy 盘，把成品包解压进去

1. 用 [Ventoy](https://www.ventoy.net/) 把 U 盘做成 Ventoy 盘（官方工具，一遍装好）。数据盘留 ≥ 2 GiB。
2. 拿到成品包，两种方式任选：
   - **直接下载（推荐）**：去 [Releases](https://github.com/tao1kb/dorch/releases/latest) 下载 `qorch-ventoy-<版本>-with-iso.tar.gz`（约 1.3 GiB，官方 live ISO 一起打在里面）。
   - **本地自己打**：官方 ISO 已在手时，在仓库里一条命令：

     ```sh
     ./scripts/make-ventoy-payload.sh --iso /path/to/archlinux-*-x86_64.iso --bundle --with-iso
     # → dist/qorch-ventoy-<版本>-with-iso.tar.gz（约 1.3 GiB）
     ```

3. 解压到 Ventoy 数据盘根目录，完事，没有别的配置：

   ```sh
   tar -xzf dist/qorch-ventoy-*-with-iso.tar.gz -C /run/media/arch/<Ventoy 数据盘>
   ```

   解压后数据盘根目录：

   ```
   <数据盘>/
   ├── archlinux-YYYY.MM.DD-x86_64.iso   # 官方 live ISO
   ├── QORCH/                            # 向导、探针、lvgl 界面、boot.sh
   └── ventoy/ventoy_grub.cfg            # 已按这个 ISO 文件名填好的启动菜单
   ```

只想带 payload（官方 ISO 自己下、自己放根目录）：改用 `--bundle`（约 0.6 MB），解压后把 ISO 放进数据盘根目录，效果一样；不想用包也行，手工摆放见下文「不用成品包：手动摆放」。

### 2. 启动，按 F6

- 目标机从 U 盘启动进 Ventoy 菜单，按 **F6** 选 `qorch — CLI 装 Arch（官方 Live + CLI 外挂）`。
- 官方 live 内核起来后自动跑盘上的 `QORCH/boot.sh`，几秒后 lvgl 中文界面直接出现在屏幕上（tty9；tty1 收日志，tty2（Ctrl+Alt+F2）是 root shell 兜底）。
- 需要联网：向导第一步判活并选镜像源。默认源在 `payload/ventoy/mirror.conf`；临时换源不用改文件，启动项加内核参数 `qorch.mirror=https://…/archlinux` 即可。

### 3. 跟着向导点几下（你只需要动手五件事）

1. **手机扫码**登录 `qoderclicn`：二维码画在屏幕上，扫完按屏幕提示确认。
2. **选一块盘**：整块盘会被擦除（`wipe=true`），容量至少 20 GiB，先备份。
3. **选桌面**：KDE / GNOME / Xfce4 / 保持命令行。
4. **核对确认页**：中文方案摘要（磁盘与容量、启动/系统分区、桌面/登录/输入法/语言、电脑名/时区/账号、软件包数量与类别），核对无误按 1 才继续。
5. **设账号密码**：只进内存和 600 权限的 `creds.json`，不进配置文件、不进日志。

其余步骤（探针、起草配置、`archinstall --dry-run`、写盘、收尾）全自动；写盘前四道闸（见下文「碰盘之前的四道闸」）任一不过就停。

### 4. 拔盘重启，进新系统

- 完成页会整屏提醒：**拔掉 U 盘再重启**。重启后进硬盘里的新系统。
- 桌面路径直接进中文桌面（SDDM / GDM / LightDM + fcitx5 拼音，KRunner / 文本编辑器实测 `nihao` → 你好）；「保持命令行」首启自动出二维码，手机扫一下完成登录（见「目标系统首启登录」）。
- 新系统已带好：`qoderclicn`（免再次下载、免二次扫码，复用 live 的登录态）、`qodercn` / `qorch-cli` 别名、桌面入口、`qodercn-web`（需要网页/手机端远程时手动启动，不自动常驻，配对 `https://qoder.cn/agents`）；`qodercn` 界面默认简体中文。
- 同一张 Ventoy 盘可以接着装下一台：校验过的安装包缓存在数据盘 `QORCH/cache`（live 里是 `/run/ventoy/QORCH/cache`，盘可写且剩余 ≥ 100 MiB 才启用），重复装不再下一遍。
- ⬜ 真机 Ventoy 冷启动与真机首启扫码还没验过，QEMU 等价路径已验（见状态节）。想换桌面或重装：同一张盘再走一遍向导，整盘重装。

### 换新的官方 ISO（月度更新）

Arch 官方 live ISO 每月出新版，qorch 不自建 ISO，所以只需要把菜单指向新文件：

1. 下载新 ISO（`archlinux-YYYY.MM.DD-x86_64.iso`）放到数据盘根目录。旧 ISO 先留着，新版本启动验过再删。
2. 用新 ISO 重跑脚本，重新生成菜单：

   ```sh
   ./scripts/make-ventoy-payload.sh --iso /path/to/archlinux-新版本-x86_64.iso
   ```

3. 把 `payload/ventoy/ventoy_grub.cfg` 拷到数据盘 `/ventoy/ventoy_grub.cfg` 覆盖旧的（或 `--bundle` / `--bundle --with-iso` 重新打整包解压）。`QORCH/` 不用动，它与 ISO 版本无关。
4. 偷懒做法：只改 `/ventoy/ventoy_grub.cfg` 里的 `set iso_path="/archlinux-新文件名"` 这一行也行；推荐走脚本，有 `tests/test_grub_cfg.sh` 兜底。

不用改 UUID：开机时 GRUB 用 `search` + `probe` 现场取 ISO 所在分区的 fs-uuid，再传 `img_dev` / `img_loop`，内核与 initramfs 都来自官方 ISO 自己。目前菜单只挂一个 ISO；想同时保留多个版本需要在 `ventoy_grub.cfg` 里另加 menuentry。

### 不用成品包：手动摆放

1. 用 Ventoy 把 U 盘做成 Ventoy 盘，官方 Arch live ISO 放到数据盘根目录（只支持官方 live ISO）。
2. 生成并摆放：

   ```sh
   ./scripts/make-ventoy-payload.sh --iso /path/to/archlinux-*-x86_64.iso
   ```

   | 本地产物 | 放到数据盘 |
   | --- | --- |
   | `payload/ventoy/QORCH/`（整个目录） | 根目录 `QORCH/` |
   | `payload/ventoy/ventoy_grub.cfg` | `/ventoy/ventoy_grub.cfg` |

3. 数据盘是 FAT32 镜像：加 `--img /path/disk.img` 直接写进去（mtools，不用 root）。

## 三十秒

| 问题 | 回答 |
| --- | --- |
| 它是什么 | 官方 Arch live + Ventoy 外挂，U 盘上跑向导，装完是一台能开机的 Arch |
| 谁在干活 | 模型写 `archinstall` 配置；脚本补机械字段、跑校验；`archinstall` 自己装；最后一个键由你按 |
| 现在能装吗 | 能。Xfce4 于 2026-12-23 走完 QEMU live 完整安装 + `qoderclicn` bundle + `seal` 复核 + 目标盘冷启动进中文桌面；KDE / GNOME 于 2026-12-24 用独立桌面台架跑通（真实装包、真实 `configure_desktop_im`、目标盘不带介质冷启动进中文桌面；GNOME `gnome-text-editor` 与 KDE KRunner 均实测 `nihao` → 你好）。真机 Ventoy 冷启动、新 payload 目标机中文界面实机验证、KDE/GNOME 的 qorch live 向导/扫码全链路仍 ⬜（见状态节） |
| 现在装不了什么 | 「保持命令行」尚未完整安装复验；KDE / GNOME 只验到桌面台架，未在 qorch 当前分支重走 live 向导 + 扫码 + archinstall；`gfx_driver` 只验到字段级，实机拉包未验；`qodercn remote-control` 实际配对与远程执行未验 |
| 它不做什么 | 不做自有 ISO、不预置 rootfs、不碰你的密码、不提供"跳过校验"开关 |

## 它是怎么跑的

向导的阶段顺序就是下面这个；想核对，直接看 `profile/airootfs/usr/local/bin/qorch-wizard` 的 `main()`。

```
Ventoy 菜单（F6）
  └─ 官方 archlinux-*.iso 的内核与 initramfs
      └─ systemd.run=/run/ventoy/QORCH/boot.sh
          ├─ 把 CLI 运行时、探针、向导装进 /usr/local
          └─ qorch-console.service（tty1）
              ├─ prepare-live.sh      等网络、装 qrencode/freetype2
              └─ qorch-wizard
                   入口        起 lvgl，之后全程不再把屏幕交回命令行
                   联网        判活 + 选镜像源
                   就绪检查    CPU 核数、内存、能装的盘有几块
                   登录        扫 qoderclicn 的 device-flow 二维码
                   探针        只读硬件信息 → JSON
                   选盘        列出可装的盘，你挑一块
                   选桌面      KDE / GNOME / Xfce4 / 保持命令行
                   起草        模型直出 archinstall 配置
                   你审        中文方案摘要（磁盘/分区/桌面/系统/软件包）画在确认页，按 1 才走
                   账号密码    只进内存和 600 权限的 creds 文件
                   dry-run     archinstall 自己校验这份配置认不认
                   真装        写盘
                   收尾        把 CLI 运行时、登录配置和网页入口搬进新系统
                   完成页      「安装完成，请拔掉 U 盘后重启」
```

整机用三个 VT：**tty9 是界面**（独占一块空 VT，没人跟它抢重绘），tty1 收日志，tty2 是 root shell（Ctrl+Alt+F2）。底栏那行是遥测，心跳停了就是卡住了。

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

`ui/main.c` 是这块 lvgl 界面的全部代码（1208 行，纯 C，无生成代码），`ui/lv_conf.h` 是它的配置，
`ui/Makefile` 一条命令重建：

```sh
# lvgl 不进仓（199MB）。钉跟车二进制同源的那个 commit（不是 tag v9.3.0 指的 c033a98）
git init ~/lvgl && git -C ~/lvgl remote add origin https://github.com/lvgl/lvgl.git
git -C ~/lvgl fetch --depth 1 origin 6ec2c47ceed51dd8872a48dd935aecc70fa01ffe
git -C ~/lvgl checkout FETCH_HEAD
make -C ui LVGL_DIR=~/lvgl OUT=/tmp/qorch-ui      # built /tmp/qorch-ui (1102104 bytes)
```

跟车二进制 `payload/ventoy/qorch-ui`（1102104 字节，md5 `63bbcb82125f6903b7f1a32bf044e05f`）由当前源码编出；
**体积一致、连编两次稳定**，md5 因编译器版本不同而不同。所以这里承诺三件事——**可审计**（源码在）、
**可重建**（一条 make）、**可核对**（`scripts/verify-ui-source.sh --strict` 比对二进制内嵌的 14 个 `/run/qorch` 路径与源码是否完全一致）；
不承诺"任何机器编出同一个 md5"，那要钉死工具链，属于 reproducible builds 的范畴。

细节与依赖见 [`docs/BUILD-UI.md`](docs/BUILD-UI.md)。

## 已知取舍（不假装没有）

- **包管理器镜像只有一个出处**：`payload/ventoy/mirror.conf`，`boot.sh` 与 `prepare-live.sh` 都读它。
  临时换源不用改文件，Ventoy 启动项加内核参数 `qorch.mirror=https://…/archlinux` 即可覆盖。
  不做"自动测速选源"——live 里没有可信基准，选错比选慢更糟。
- **CLI 版本钉死并校验**：`qoderclicn 1.2.4`，现场从 `static.qoder.com.cn` 下载，校验钉死的 sha256 后落 tmpfs；
  失败 fail-closed，不假装登录可用。不再走 npm，也不需要 nodejs。
- **带宽复用**：校验过的安装包会在 Ventoy 数据盘可写且剩余 ≥100 MiB 时缓存到 `/run/ventoy/QORCH/cache`
  （每次复用前重新校验 sha256，坏缓存重下，空间不足退回 tmpfs），同一张盘重复安装不再下第二遍 ~92 MB。
  安装收尾把 `qoderclicn` 二进制与 live 登录配置复制给目标用户 `arch`（`~/.qoder-cn`，0700、go-rwx，
  清理 tmp/logs/凭据事务锁），并建好 `qodercn`、`qorch-cli`、`qodercn-web` 与桌面入口；
  `qodercn-web` 手动启动 `qoderclicn remote-control` 供 `https://qoder.cn/agents` 配对使用，
  **不自动常驻**，也不额外安装浏览器包。`qodercn` 的 `~/.qoder-cn/settings.json` 默认写入
  `ui.language=zh-CN`（1.2.4 未设置时强制英文，不看 `LANG`），用户显式改过的语言不覆盖。
- **ISO 文件名不写死**：`payload/ventoy/ventoy_grub.cfg` 由 `make-ventoy-payload.sh --iso <官方 Arch live ISO>`
  从模板 `ventoy_grub.cfg.in` 按实际 ISO 文件名生成（不入库），放到 Ventoy 数据盘 `/ventoy/ventoy_grub.cfg`。
  启动参数与 ISO 自带 `boot/grub/loopback.cfg` 同款：开机时 GRUB `search` + `probe` 现场取 ISO 所在分区的
  fs-uuid，传 `img_dev=UUID=… img_loop=<ISO>`，不再写 `archisosearchuuid`。换月度 ISO 只需用新 ISO 重跑一遍脚本。
- **界面上屏是正向白名单**（`payload/ventoy/ui-filter.sh`）：只放行我方带时间戳的行、`!!` 错误行、
  几个已知状态句，其余一律不上屏，再叠一层凭据/URL/token 字样硬拒。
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
3. **你**：确认页给 6 行以内自然语言摘要（用哪块磁盘及容量、启动/系统分区、桌面/登录/输入法/语言、电脑名/时区/账号、软件包数量与类别），核对后按 1 才继续。
4. **不猜**：模型拿不到密码，也决定不了目标盘 —— 盘是你在"选盘"那一步选的。

> **这一页的读法。** 本页由 qorch 项目整理，事实以仓库里的日志、`docs/` 下的记录和证据目录为准，最后更新 2026-12-24（KDE / GNOME QEMU 桌面台架：真实装包 + 真实 `configure_desktop_im` + 目标盘冷启动、GNOME 实测中文打字；Xfce4 live 完整安装 + qoderclicn 复用与默认中文）。
> 全页只用三种记号，看到就知道深浅：
>
> | 记号 | 意思 |
> | --- | --- |
> | ✅ | 验过，能指到日志、文件或截图的哪一行 |
> | ⬜ | 没验过，或者动手了没验通。**不写成"已完成"** |
> | ⚠️ | 验过，但有边界；边界写在同一行里，不另外藏 |
>
> 拿不出出处的一律 ⬜。这是本页唯一的硬规矩。

## 状态（2026-12-24）

先摆验过的，再摆没验的，最后摆验过但有边界的。✅ 后面都写出处；写不出出处的，不算。

### 一、安装链路：qoderclicn 版本验过的

| 环节 | 状态 |
| --- | --- |
| 官方 live + Ventoy 外挂启动 | ✅ QEMU 等价启动：tty9 出 lvgl 向导界面，tty1 只收日志（真机 Ventoy 冷启动仍 ⬜） |
| 扫码登录 | ✅ QEMU 里人工真扫 qoderclicn 的 device flow |
| 硬件探针 | ✅ 只读，出 JSON |
| 模型 → archinstall 配置 | ✅ qoderclicn 1.2.4 直出，没有中间翻译层；校验门禁全 PASS、dry-run 通过 |
| `archinstall` 真装 | ✅ 2026-12-23 QEMU 写入 `/dev/vdb`：`Installation completed without any errors`、`seal=ok` |
| 冷启动进目标系统 | ✅ 只接 OVMF + 目标盘（不带 `-kernel` / ISO / Ventoy 数据盘）冷启动，截图确认进入 Xfce4 中文桌面；另有 dorch 时期 KDE 真装记录 |
| 目标系统里 CLI 可执行 | ✅ `/opt/qoder-cli/qoderclicn` 与 live sha256 一致（`421e0b87…`），`--version` 报 1.2.4 |
| 目标系统免二次扫码 | ✅ `qodercn status --output json` 返回 `logged_in:true`（`auth_source=local`、`login_method=browser`） |
| 目标系统 Web / 手机入口 | ⚠️ `qodercn-web`、桌面入口与 `remote-control` 调用已接好；实际配对与远程执行仍 ⬜ |

### 二、桌面与中文：KDE / GNOME / Xfce4 已验，保持命令行待验

| 项 | 状态 |
| --- | --- |
| 安装期桌面四选一 · KDE 路径（dorch 时期） | ✅ 实装：`archinstall.json` 里 `greeter=sddm`、`profile={"main":"Desktop","details":["KDE Plasma"]}`（强制覆盖模型输出） |
| ↳ KDE（2026-12-24 QEMU 桌面台架） | ✅ 20 GiB 目标盘真实装包（与 `provider/plan.sh` 的 MAP 一致）+ 真实 `configure_desktop_im` + 目标盘不带介质冷启动：SDDM 自动登录 Plasma Wayland，`/etc/environment` 仅 `XMODIFIERS`，`kwinrc` 指向 `fcitx5-wayland-launcher.desktop`，欢迎中心已抑制，`ksecretd` 存活且无目录权限错误，fcitx 诊断/云拼音通知 0（`notify_method_calls: 0`），KRunner 实测中文输入；29 项台架检查全 PASS（`~/qorch-work/vm-desktop/kde-report.txt`、`kde-1.png`、`typing/kde-fresh-typing-*.png`）。边界：不是 qorch live 向导/扫码全链路 |
| ↳ Xfce4（QEMU live 完整安装 + 目标盘重启） | ✅ 2026-12-23 真装走通：`archinstall` 完成、`seal=ok`，目标盘 Xfce4/lightdm/`zh_CN.UTF-8` 与 `qoderclicn 1.2.4`、machine 记录齐全，桌面路径跳过 lvgl 首启单元；随后只接 OVMF + 目标盘冷启动（不带 `-kernel`/ISO/Ventoy 数据盘），截图确认直接进 Xfce4 中文桌面（目标盘为本次安装产物） |
| ↳ GNOME（2026-12-24 QEMU 桌面台架） | ✅ 20 GiB 目标盘真实装包（`gnome gdm fcitx5...`）+ 真实 `configure_desktop_im` + 目标盘冷启动：GDM 自动登录 GNOME 51.2 Wayland，系统 dconf 标记欢迎导览已看（无 gnome-tour），无锁屏警告，`/etc/environment` 不设全局 `GTK_IM_MODULE`，fcitx 诊断与云拼音通知均为 0（`notify_method_calls: 0`）；43 项台架检查全 PASS（`gnome-report.txt`、`gnome-1.png`）。保留 VM 在 `gnome-text-editor` 实测 `nihao` → 你好（`typing/gnome-fresh-typing-*.png`）。边界同上 |
| ↳ 保持命令行 | ⬜ 代码写了，尚未完整安装复验；目标机首启出码见下方独立行 |
| 目标机首启进图形登录页 | ✅ KDE 冷启动直接到 `sddm` 中文页「选择用户并输入密码」；GNOME 冷启动到 `gdm` 自动登录 GNOME Wayland 桌面；Xfce4 目标盘冷启动直接进 `lightdm` + Xfce4 中文桌面，不再是 tty9 lvgl |
| 桌面中文 | ✅ KDE 的 Kicker 菜单全中文（常用应用程序 / 全部应用程序 / 帮助 / 工具 / 开发 / 系统 / 影音 / 常用位置 / 睡眠 / 重启 / 关机 / 会话）。`/etc/locale.conf` 只写 `LANG=zh_CN.UTF-8` —— 多写一行 `LC_MESSAGES=C.UTF-8` 就会把 gettext 优先级顶掉，这是本次踩实的根因 |
| 中文输入法 | ✅ fcitx5 + 拼音：Xfce4 已验；GNOME 2026-12-24 新目标盘保留 VM 的 `gnome-text-editor` 实测 `nihao` 出候选并空格上屏“你好”（`typing/gnome-fresh-typing-1-candidate.png`、`gnome-fresh-typing-2-committed.png`）；KDE 同轮保留 VM 的 KRunner 搜索框实测 `nihao` 出候选并空格上屏“你好”（`typing/kde-fresh-typing-2-candidate.png`、`kde-fresh-typing-3-committed.png`）。Wayland 诊断通知与「启用云拼音」首启提示已隐藏/预关闭，两桌面台架 `notify_method_calls: 0`。⚠️ GNOME Shell 总览输入框候选依赖 kimpanel，未装第三方扩展，见第五节 |
| KDE 欢迎中心 / ksecretd | ✅ 2026-12-24 台架：`plasma-welcomerc` 的 `LastSeenVersion=6.8.4` + 自启项隐藏，无欢迎中心进程/日志；`~/.local`、`~/.local/share`、`~/.local/share/kwalletd` 属主 1000:1000，`ksecretd` 存活、dbus 激活正常、无权限错误（`kde-report.txt`）；KRunner 实测中文输入。边界：台架未走完整 live 向导；Xfce4 无 kwallet，不适用 |
| fcitx「Wayland 诊断」弹窗 | ✅ 2026-12-24 KDE/GNOME 台架均 `notify_wayland_diag_lines: 0`、`notify_method_calls: 0`：KDE 只留 `XMODIFIERS` + KWin 拉起 `fcitx5-wayland-launcher`；GNOME 用上游 `HiddenNotifications` 隐藏诊断通知并预写 `pinyin.conf FirstRun=False` 关闭云拼音提示（`notify_cloudpinyin_lines: 0`）。⚠️ GNOME Shell 总览候选需 kimpanel（官方仓库无），见第五节 |
| 目标机启用的单元 | ✅ `multi-user.target.wants` 只有 `NetworkManager.service` 与 `remote-fs.target`，**没有** lvgl / firstboot 登录单元 |
| 无桌面路径的 lvgl 登录页 | ✅ tty9 常驻，中文零方块（`freetype2` + `wqy-microhei` + 1.09MB 二进制）。**只管「保持命令行」的机器**，桌面路径不启用 |
| 目标系统首启出码 | ⬜ `qorch-firstboot.service` 调 `firstboot-login`：已登录则跳过，否则 `qoderclicn login` 出码，PNG 落到 `/tmp/qr.png`，lvgl 300ms 轮询画成卡片；仅「保持命令行」路径，待 VM/实机复验 |
| 双语契约 | ✅ live 环境与脚本/日志文案走英文（`LANG=C.UTF-8` + `LC_MESSAGES`），第三方 CLI 的中文只进 `/var/log/…` 与 `/run/qorch/last-error.txt`；目标系统 `/etc/locale.conf` 固定 `LANG=zh_CN.UTF-8`（桌面与输入法中文），纯文本 TTY 缺 CJK 字形的代价已接受 |
| UI 文案重编 | ✅ 中性文案已重编为 `qorch-ui`（内嵌 14 个 `/run/qorch` 路径）；**源码已进仓**（`ui/main.c` + `ui/lv_conf.h` + `ui/Makefile`），`make` 可重建同体积二进制 |
| ↳ UI 真实渲染（live 的 tty9） | ✅ 2026-12-22 首轮端到端：首屏「准备您的 CLI」与登录页「登录您的 CLI 账号」无方块、心跳在动（证据轮次 `2026-12-22-kde-01/shots/01`、`shots/03`，见文末「证据在哪」）；`ui_start()` 进门即 `chvt 9` |
| 确认页配置摘要 | ⚠️ 自然语言 5 行摘要（40G 磁盘/启动分区+系统分区/XFCE/账号/软件包类别），单测通过；2026-12-23 全新 QEMU live 确认页截图已核（`review-zh.png`，显示系统语言：简体中文，页面无 /dev/vdb、/boot、fat32、btrfs 等代码），完整全新安装复验待完成；UI 清单 6 行并过 `verify-ui-source.sh --strict` |
| qodercn 复用与网页入口 | ⚠️ `stage_bundle` 复制 `/run/qoder-cn` → `/home/arch/.qoder-cn`（0700/go-rwx、去 tmp/logs/锁）、建 `qodercn`/`qorch-cli` 别名、`qodercn-web`（`qoderclicn remote-control`）、桌面「Qoder CLI」「Qoder 网页 / 手机远程」与 SUMMARY 说明，源码/单测通过；2026-12-23 QEMU 全新安装后目标机 `qodercn status --output json` 返回 `logged_in:true`（`auth_source=local`、`login_method=browser`），CLI 免扫码复用 ✅；`ui.language=zh-CN` 默认中文已写入 live/目标/首启配置与单测（隔离 HOME 实测 TUI 中文），新 payload 全新安装实机验证 ⬜；remote-control 实际配对与远程执行 ⬜ |
| Ventoy 缓存复用安装包 | ⚠️ 本地 HTTP 单测通过（首次存缓存、命中死端口也成功且零下载、坏缓存重下、空间不足退回 tmpfs）；真 Ventoy 盘 ≥100 MiB 场景待实机复验 ⬜ |

### 三、安全、配置与发布：验过的

| 项 | 状态 |
| --- | --- |
| 配置封口复核（seal）· 机制往返 | ✅ 键序/缩进无关、改内容拒装、缺侧车 fail-closed；2026-12-21 修掉封口顺序 bug（包注入移到 `plan.sh` 封口之前，封口为最后一步），`tests/test_validate.py` **25/25**（含注入 → 封口 → 复核 PASS，封口后改包 → FAIL） |
| 向导真装时的自动复核（KDE / dorch 时期） | ✅ 2026-12-22 真装跑通：目标机 `/var/lib/doubao/machine/seal-verify.txt` 首行 `seal=ok`（证据轮次 `2026-12-22-kde-01`）；qorch Xfce4 2026-12-23 复验 `seal=ok`（`/var/lib/qorch/machine/`） |
| 忘拔 U 盘仍回 live | ✅ 2026-12-22 真装后介质仍在场冷启动：固件 `BdsDxe: loading Boot0002 "Linux Boot Manager" from HD(1,GPT,…)/\EFI\systemd\systemd-bootx64.efi`，直接进硬盘的 KDE，不回安装器；拔盘再开一次（`BootNext` 已被消费）仍进系统。⚠️ 本轮走的是「固件里已有条目 → 只写 `BootNext`/`BootOrder`」分支，**新建 `qorch` 条目那条分支未覆盖**（证据同上目录 `shots/05`、`shots/06`、`shots/07`、`files/efibootmgr-before-coldboot.txt`） |
| btrfs 子卷布局 | ✅ 基线 = archinstall 默认 5 子卷（`@ @home @log @pkg @snapshots`，根落 `@`，`subvolid=256`）。单根是后置项，不再按单根推进；`"btrfs": []` 并不等于单根 |
| 中文渲染前置断言 | ✅ `tests/zh-verify.sh` 只读检查字体/freetype/UI 单元/locale（临时根自检 PASS/FAIL 两路都过） |
| 发布前扫描 | ✅ 无 key/token/私钥；仅 `/etc/shadow` 的合法权限映射与文档描述；最大跟踪文件约 1 MB；MIT LICENSE 已齐 |

### 四、还没验的（不许写成已完成）

| 项 | 现状 |
| --- | --- |
| 保持命令行路径 | ⬜ 代码写了，目标机「保持命令行」首启出码（`qorch-firstboot.service` / lvgl 中文首屏 / 扫码）尚未完整安装复验 |
| KDE / GNOME 的 qorch live 向导全链路 | ⬜ 2026-12-24 桌面台架已验真实装包、真实 `configure_desktop_im` 与目标盘冷启动；qorch live 向导里的扫码、模型配置、archinstall 真装与 bundle 尚未在这两条桌面路径上重跑（KDE 有 dorch 时期真装记录） |
| `gfx_driver` 实机拉包 | ⬜ 字段级 12 个用例全对（TU/GA/AD/GB → `nvidia-open` 内核模块；Pascal / 认不出代号 → `nouveau`；AMD / Intel / 混合显卡 / 无 GPU / probe 损坏 → `All open-source`）。但 QEMU 的 GPU 是虚拟设备，探针拿不到真厂商名，所以**没在真机上验过拉包**。AMD 与 Intel 不切分支：`All open-source` 已含其驱动共 11 个包，Intel 分支 6 个、AMD 分支 4 个，切过去是减配 |
| `zh-verify.sh` 在真实目标系统首启后跑 | ⬜ 脚本就绪，只到临时根自检 |

> 2026-12-24：`ksecretd` 与 fcitx「Wayland 诊断」弹窗已由 KDE / GNOME 桌面台架复验（见第二节）；范围是真实装包 + 真实 IM 配置 + 目标盘冷启动，不是 live 向导全链路，Xfce4 不涉及 kwallet。

### 五、验过但有边界

| 项 | 边界在哪 |
| --- | --- |
| GNOME Shell 总览输入框 | ⚠️ 桌面应用（`gnome-text-editor`）中文输入已实测；GNOME Shell 总览 / 活动搜索的输入候选需要 kimpanel 扩展，Arch 官方仓库未提供，qorch 不打包第三方扩展，不把它算进已验范围 |
| 桌面台架 vs 完整 live 向导 | ⚠️ 2026-12-24 KDE/GNOME 台架使用真实包集合、真实 `configure_desktop_im` 与目标盘冷启动，验证的是桌面、登录管理器、输入法与首启配置；未在 qorch 当前分支重走 live 向导扫码 / 模型起草 / archinstall / bundle 全链路 |
| 首启扫码闭环 | ⚠️ QMP / HMP / VNC 键盘注入全都失败过，扫码是**人工值守真验**，不宣称全自动 |
| CLI 风控 | ⚠️ 曾遇 `Access denied`、设备 ID 变化、`login_required`；风控期间由作者用 CodeBuddy 继续本地验证，衍生品是独立仓 **cbrch**，本仓运行时定位不变 |

> **2026-12-23 起引擎最终切到 qoderclicn（Qoder CN CLI 1.2.4）。** 现场从 `static.qoder.com.cn`
> 拉原生二进制并校验 sha256（约 91.6 MB 下载 / 205 MiB 落盘，tmpfs），登录走 `qoderclicn login`
> 的 device flow，授权 URL 由 `qrencode` 画成 PNG；不再需要 nodejs/npm，也不再要求 API Key。
> 下面这一节写于 dorch 时期、用的是 doubao CLI，**保留作历史记录，不代表当前实现**；
> 当前口径见 `docs/ENGINES.md` 与 `docs/QORCH-PROBE.md`。
>
> **qoder 登录配置复用（2026-12-23 晚起）**：上面"登录态不搬"是 doubao CLI 时期的历史结论。
> 按用户要求，qoderclicn 的 live 登录配置现在由 `stage_bundle` 复制给目标用户 `arch`
> （`/home/arch/.qoder-cn`，0700、go-rwx、清 tmp/logs/事务锁），目标机 `qodercn` / `qodercn-web`
> 直接沿用同一账号；2026-12-23 QEMU 全新安装复验目标机 `qodercn status --output json` 返回
> `logged_in:true`，无需二次扫码。若配置失效，「保持命令行」路径的 `firstboot-login` 仍会回到扫码流程。只复制配置，不打印内容、
> 不写日志、不写 Ventoy 盘。

## 目标系统首启登录（三步自动跑，扫码那一下要人）

> 适用范围：**选择「保持命令行」的机器**。选了桌面（KDE / GNOME / Xfce4）的机器不进这条链，装完直接由 `sddm` / `gdm` / `lightdm` 接管登录。

1. `qorch-ui.service`（目标机）/ `qorch-ui-live.service`（live）起 lvgl 到 tty9，先显示"等待您自备的 CLI 生成二维码…"。
2. `qorch-firstboot.service`（oneshot）跑 `/usr/local/lib/qorch/firstboot-login`：等网（最多 60s，失败写 `no-network` 到 `/tmp/qorch-login-state`，**不阻塞系统**）→ 若安装收尾复制来的 `/home/arch/.qoder-cn` 存在且 `qoderclicn status --output json` 报 `logged_in:true`，直接写 `signed-in` 退出 → 否则 `qoderclicn login` 打印 device URL，`qrencode` 画 `/tmp/qr.png`（URL 只进 0600 临时文件，不写日志）。
3. lvgl 每 300ms `access("/tmp/qr.png")`，文件出现即重画卡片；扫完 CLI 退出，脚本 `rm` 掉 PNG（二维码已经失效，留着没用），再用 `status` 确认登录态。没扫成 → 日志写原因，`systemctl restart qorch-firstboot` 重试。

凭据只落本地：live 的 `/run/qoder-cn`（tmpfs，0700）与目标用户 `/home/arch/.qoder-cn`（0700、go-rwx，仅由安装收尾从 live 复制），不写镜像、不进仓库、不写 Ventoy 盘。

## 历史结案：豆包 CLI 的凭证继承为什么不做（qoderclicn 例外见上）

早先试过把 live 里扫码登录的 `doubao-cli-pc-login/` 整目录搬进目标机（复制 + `chmod 700/600` + `chown 1000:1000` + 家目录软链）。文件确实到位了，但目标系统里 `doubao auth status` 读不出来：root 报 `auth_unavailable: 无法访问用于保存设备身份的安全存储`，uid 1000 下两次超时、零输出。

**先划范围**：下面这条是在 **2.41.1** 上逆出来的；2026-12-22 装机拉到的是 **2.48.2**（见状态表），中间隔了好几个小版本，**没有逐版本重验**。所以按「2.41.1 上成立、2.48.2 上未重验」读，别当永久定论 —— 真要动这块，得先在新版本上把同样的字符串证据重跑一遍。

逆向 CLI 2.41.1 的 native 二进制（只读，`sha256` 与官方清单一致）查清了根因 —— 登录态是三层，搬文件只搬了第一层：

| 层 | 内容 | 随文件复制 |
| --- | --- | --- |
| session / account | token、`session.db` | ✅ |
| OSCrypt 密钥 | 绑 OS 凭证存储（Secret Service / KWallet，没有后端就 fail-closed） | ❌ |
| device identity | `PcUuid` = f(`/etc/machine-id`, 主板序列号)，且要向 `DeviceService` 注册 | ❌ |

二进制里的直接证据：`/etc/machine-id`、`[PcUuid] Linux board serial and machine-id unavailable`、`OSCrypt did not initialize a backend.`、`Selected backend for OSCrypt: `、`KWALLET5/6`、`[DeviceService] registration failed, stage=2 device_error=5`。命令行首启没有图形会话 → 没有 D-Bus Session Bus → Secret Service 起不来；换机后 machine-id 又变了 → 设备身份服务端不认 → 登录态判废。所以"绑了 live 的 machine-id 还是超时"，是两道关卡叠在一起。

**结论：设备绑定是设计使然，硬继承等于绕服务端风控（违背合规第 5 条），不做。** 安装器只搬 CLI 运行时（省 244M 重下载），登录态首启现扫一次码。代码里对应的凭证复制段、`stage_credentials` 交互已删除；`firstboot-login` 的 `signed_in()` 仍按退出码判登录（有 HOME 没凭据时 rc=4），保证已登录的人不会被反复要求扫码。这是豆包时期的结论；qoderclicn 的登录配置复用机制与验证记录见 `docs/ENGINES.md`。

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
2. **第三方二进制不进仓库**：qoderclicn 运行时不内置进盘，安装/登录阶段现场从官方地址下载并校验 sha256；仓库只放我们自己的脚本、探针和界面代码。
3. **隐私 / 凭据**：仓库与镜像不预置任何 token 或凭据。qoderclicn 登录 token 只落 live 的 tmpfs `/run/qoder-cn` 与目标用户家目录 `/home/arch/.qoder-cn`（0700、go-rwx，仅在你亲手扫码登录后由安装收尾复制，复制过程不打印、不写日志、不写 Ventoy 盘），不进镜像、不进仓库。登录与模型请求由**你自备的 CLI** 直接与对应服务商通信，条款与隐私政策由你和该服务商之间的约定决定，本项目不代为承诺、不代持凭据。
4. **数据丢失免责**：安装是整盘擦除（`wipe=true`）。写盘前必须过 schema 白名单、屏幕上的确认页、`archinstall --dry-run`，以及配置封口复核（`.sha256`，评审后配置被改即拒装）。这几道门不提供"跳过"。盘上原有数据请自行备份，本项目不承担数据丢失责任。
5. **不绕认证 / 风控**：登录一律走 CLI 自己的扫码流程，不伪造二维码、不代持 token、不重放会话、不自动代替用户做账号操作。跳过登录的后果只有一个：装完系统，你自备的 CLI 用不了。
6. **商标 / 第三方名称声明**：qorch 不是 Arch Linux 官方项目，未获 Arch Linux 项目背书；本项目与任何第三方 CLI / App 的提供方也无隶属、赞助或背书关系。"Arch Linux" 及各第三方产品名是各自所有者的商标，这里只作事实描述。UI 口径与之一致：登录页标题是"登录您的 CLI 账号"，App 只写"使用对应手机 App 扫码"，并在同一屏用小字注明"第三方名称 / App 仅用于说明兼容性，本项目与相关公司无隶属、赞助或背书关系"。对外文案不把第三方品牌当作操作主体。

内部路径（`/usr/local/lib/qorch/`、`/run/qorch/`）与对外名称统一为 **qorch**；目标系统的 CLI 命令为 `qoderclicn`，并提供 `qodercn` / `qorch-cli` 别名与 `qodercn-web` 入口。对外可见的项目名、hostname 与 UI 文案都是 **qorch**。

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
│   ├── plan.sh          探针 → 提示词 → qoderclicn -p → 抽取 → 补机械字段 → 校验
│   └── validate.py      写盘前的安全门禁（设备/容量/挂载/分区/包名）
├── profile/             archiso profile（形态 C，非主路径；构建时由 provider 同步）
├── payload/ventoy/      U 盘根内容
│   ├── ventoy_grub.cfg.in  Ventoy 菜单模板（按实际 ISO 生成为 ventoy_grub.cfg，不入库）
│   ├── boot.sh          systemd.run 入口
│   ├── qorch-wizard     向导（脚本真源在 profile/airootfs/usr/local/bin/）
│   ├── ui.sh            终端 UI 组件
│   ├── status.sh        底栏遥测
│   ├── login.sh         登录（qoderclicn device URL → qrencode PNG）
│   ├── prepare-live.sh  等网络、装 qrencode/freetype2
│   ├── pull-engines.sh  拉取/校验/缓存 qoderclicn
│   ├── qoderclicn-shim  目标机 qoderclicn 包装/按需下载
│   └── QORCH/           生成物（make-ventoy-payload.sh 产出，不入库）
├── payload/target/      装进目标系统的单元与脚本（首启登录、lvgl 服务、qodercn-web 入口）
├── runtime/             CLI 运行时（第三方二进制，不入库，由你自备）
├── scripts/
│   ├── build.sh             mkarchiso 构建（形态 C）
│   ├── bundle-qorch.sh      已作废（qorch 不内置 CLI，调用即报错说明原因）
│   └── make-ventoy-payload.sh  组装 U 盘 payload；--iso 按实际 ISO 生成 ventoy_grub.cfg，--bundle 打一键包，可选写进 FAT 镜像
├── tests/               validate 单测 + zh-verify 只读断言
└── docs/                审计、流程、踩坑、验收清单、视觉规范
```

## 证据在哪

- [`docs/RELEASE-NOTES-2026-12-23-qoder.md`](docs/RELEASE-NOTES-2026-12-23-qoder.md) —— 本次 `qoder` 分支发布说明
- [`docs/ENGINES.md`](docs/ENGINES.md) —— qoderclicn 1.2.4 引擎落地、登录复用与中文默认
- [`docs/QORCH-PROBE.md`](docs/QORCH-PROBE.md) —— qoderclicn 1.2.4 探针报告
- [`docs/QORCH-FORK.md`](docs/QORCH-FORK.md) —— 与 dorch 的派生关系、命名映射及验证状态
- [`docs/audit-2026-12-19.md`](docs/audit-2026-12-19.md) —— 这一版为什么推倒重来
- [`docs/ACCEPTANCE-CHECKLIST.md`](docs/ACCEPTANCE-CHECKLIST.md) —— 照着跑就能验收的清单，每轮真装复制一份填
- 桌面路径台架证据（2026-12-24）：`~/qorch-work/vm-desktop/`（`kde-report.txt`、`gnome-report.txt`、`kde-*.png`、`gnome-*.png`、`typing/gnome-fresh-typing-*.png`、`typing/kde-fresh-typing-*.png`、`serial-*-cold.log`），运行日志 `~/qorch-work/desktop-{kde,gnome}-*.log`；脚本 `scripts/run-vm-desktop-test.sh`、`scripts/test/vm-desktop-*.sh`、`scripts/test/qmp-shot.py`
- [`docs/live-pitfalls.md`](docs/live-pitfalls.md) —— 踩过的坑，按编号
- [`docs/FLOW.md`](docs/FLOW.md) —— 早期流程的设计理由（文中流程已过时，留着记"当初为什么那样想"）
- [`docs/RELEASE-NOTES-2026-12-21.md`](docs/RELEASE-NOTES-2026-12-21.md) —— 基线发布说明，含 2026-12-22 的三处口径修正
- [`docs/brand.md`](docs/brand.md) —— 视觉规范（Quanya / 全雅取向：红只做印、九成纸八分墨两分红）

真装证据按轮次编号 `<日期>-<桌面>-<序号>` 存放（如 `2026-12-22-kde-01`），每轮有 `run-meta.md`、`logs/`、`files/`、`shots/`
（截图按 `NN-说明.png` 命名，正文里简称 `shots/NN`）。**这些目录在作者机器上，不在仓里** ——
想核某一条的原始文件，开个 issue 指个位置，我把对应文件贴出来。

---

<sub>本页由 qorch 项目整理：先说结论、再说理由，每条 ✅ 后面跟证据路径，验不过就写 ⬜。
事实以仓库日志、`docs/` 与上面那些证据目录为准；有哪一条和你的实际体验对不上，以你的体验为准，开个 issue 让我改。作者负责点头。</sub>
