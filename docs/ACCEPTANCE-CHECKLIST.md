# qorch 端到端真装验收清单

> 用途：把 README / release notes 里散落的「未闭环」项，整理成一份**照着跑就能验收**的清单。
> 每轮真装复制一份，逐条填判据与证据落点；填完即知哪些能写成「已验」。
> 本清单只讲**怎么验**，不讲代码怎么改。代码状态以仓库当前 HEAD 为准。
>
> **记号**：`[ ]` 待验 / `[x]` 当场验过、证据文件在手。
> 只有 `[x]` 且证据在，才允许把 README 状态表里的 ⬜ 改成 ✅ —— 没证据的 ✅ 就是撒谎。
> 本页由豆包整理，2026-12-22 初版；2026-12-23 qodercn 补注：`ksecretd` 与 fcitx「Wayland 诊断」弹窗均为 **KDE 路径、dorch 遗留、Xfce 不适用**，并补记 Xfce4 路径已验证；2026-12-24 qodercn 补记：KDE / GNOME 已用独立桌面台架（真实装包 + 真实 `configure_desktop_im` + 目标盘冷启动）复验，未走完整 live 向导 / 扫码链路。

## 2026-12-22 首轮结果（KDE，HEAD `f4ec532`）

证据目录 `~/darch-work/qorch-verify/2026-12-22-kde-01/`（含 `run-meta.md` 逐条判据、
`disk.qcow2`、三个 `harness/` 台架脚本）。本轮**已验三项、新暴露两个 bug**：

| 项 | 状态 | 本轮证据 |
|---|---|---|
| A 向导端到端 + seal 复核 | ✅ | `files/target-disk-evidence.txt`：`seal=ok 2026-12-22T08:21:45+00:00`；A8 五件齐全；系统能引导进桌面 |
| C 忘拔 U 盘进硬盘 | ✅ | 介质全在场、不用 `-kernel` 冷启动，`BdsDxe: loading Boot0002 "Linux Boot Manager" from HD(1,GPT,…)` → 直接进 KDE；拔盘再开仍进系统。`shots/05`、`shots/06`、`shots/07`、`files/efibootmgr-before-coldboot.txt` |
| UI 真机 tty 渲染 | ✅ | 无方块、心跳在动；`shots/01`、`shots/03` |
| ksecretd 首启崩溃（KDE 路径，dorch 遗留，Xfce 不适用） | ⬜ 待 dorch 复验 | 本轮 KDE 仍崩两次（pid 930/943，SIGABRT+core），根因查实为 chown 时机；`HEAD 45eae97` 已改代码，下一轮全新安装首登后核对。Xfce4 + lightdm 链上没有 kwallet / `pam_kwallet5`，此条不适用于 qorch Xfce4（qorch 2026-12-24 已在 KDE 路径另行台架复验通过，见 D 节；本行保留 dorch 12-22 记录） |
| fcitx「Wayland 诊断」弹窗（KDE 路径，dorch 遗留，Xfce 不适用） | ⬜ 待 dorch 复验 | 本轮 KDE 仍弹；只做归因（触发源更像 `/etc/environment` 的 `GTK_IM_MODULE`/`QT_IM_MODULE`），**未改代码**。qorch 已按桌面拆分输入法配置（KDE 不再写全局 GTK/QT_IM_MODULE，改用 KWin 的 `fcitx5-wayland-launcher`），需真装+中文复验；Xfce X11 路径不弹此 Wayland 诊断窗（qorch 2026-12-24 已台架复验并实测中文输入，见 D 节） |

**C 节覆盖边界**：本轮固件里 archinstall 已建好 `Boot0002`，走的是「已有条目 → 写 BootNext/BootOrder」
分支；**新建 `qorch` 条目的分支未覆盖**。A 节若干截图（A3/A5/A6 原始串）随装后重启被覆盖，
改用盘上证据：`pacman.log` 08:15:44→08:21:44（6 分 00 秒）、778 条 `[ALPM] installed`。

> 注意：本轮 ksecretd 的修法是父提交 `f4ec532` 之后的新提交 `45eae97`；
> 上面 A/C/UI 三项是在 `f4ec532` 上验的，`45eae97` 只动了 ksecretd 的 chown 与 README 口径，
> 不影响这三项结论。下一轮复验见 D 节。
> 归属更正：ksecretd 与 fcitx「Wayland 诊断」弹窗都只出现在 KDE 路径，是 dorch 时期遗留记录；
> qorch Xfce4 + lightdm 链上没有 kwallet，2026-12-23 已另走完 QEMU 完整安装 + 目标盘冷启动进中文桌面。

## 验前准备

- [ ] 记录本轮基线：`git rev-parse HEAD` → ______；baseline 标签 → ______
- [ ] 记录 CLI 版本：`doubao --version` → ______（目标机应与此一致）
- [ ] 准备证据目录：`~/darch-work/qorch-verify/<日期>-<桌面>-<序号>/`
- [ ] 目标盘确认无重要数据（整盘 `wipe=true`）
- [ ] 手机在手（首启扫码为人工值守，QMP/HMP/VNC 注入均失败过）

## A. 向导端到端 + seal 复核（最高优先）

这一轮是「把未闭环变已验」的核心：全程走向导，不手工分步。

| # | 步骤 | 通过判据 | 证据落点 |
|---|---|---|---|
| A1 | 冷启动进 tty1 向导 | 出向导首屏，中文零方块 | 截图 |
| A2 | 扫码登录 | `doubao auth status` 报用户 ID | 截图 |
| A3 | 探针 → 选盘 → 选桌面 | 分区表/包列表在屏幕上打印 | 截图 |
| A4 | 模型出配置 | 直出 archinstall JSON，无中间层 | `$RUN/archinstall.json` |
| A5 | dry-run | 二次 `seal_check` 通过，无 mismatch | 日志 `config seal matches` |
| A6 | 真装 | `Installation completed without any errors` | `pacman.log` 起止时间 |
| A7 | **装后 seal 复核** | **目标机 `/var/lib/doubao/machine/seal-verify.txt` 首行 = `seal=ok`** | 该文件（见下） |
| A8 | machine 记忆齐 | 目录内有 probe.json / archinstall.json / cli-version.txt / seal-verify.txt / SUMMARY.md | `ls -l` |

**A7 判据命令**（进目标系统后）：
```bash
cat /var/lib/doubao/machine/seal-verify.txt
# 期望：seal=ok 2026-… ；出现 seal=MISMATCH 或缺文件 = 未通过
```
> 历史坑：2026-12-21 KDE 那轮盘上没有 `seal-verify.txt`——该段代码比当轮载荷晚。
> **2026-12-22 已验**：目标机 `/var/lib/doubao/machine/seal-verify.txt` 首行
> `seal=ok 2026-12-22T08:21:45+00:00`，A8 五件齐全（证据 `files/target-disk-evidence.txt`）。

## B. 桌面三路径（KDE / GNOME / Xfce4 已验；保持命令行待验）

代码映射在 `provider/plan.sh` 的桌面选择段（`MAP`）：KDE 用 `sddm`；GNOME 用 `gdm`；
Xfce4 用 `lightdm-gtk-greeter` + `lightdm` 服务。注意区分 archinstall 的 `GreeterType` 枚举值
与服务名：KDE `sddm`/`sddm`，GNOME `gdm`/`gdm`，Xfce `lightdm-gtk-greeter`/`lightdm`。
2026-12-24 起 GNOME 不再用 LightDM：LightDM 下 GNOME Shell 会报 `Screen Lock disabled` /
`Screen Locking requires the GNOME display manager` 警告，改用 GDM 自动登录后消失。
每条独立跑一轮，判据如下：

| 选项 | 期望 greeter | 期望包 | 通过判据 |
|---|---|---|---|
| KDE | `sddm`（服务 `sddm`） | `plasma-desktop sddm pipewire-pulse fcitx5-im fcitx5-chinese-addons noto-fonts-cjk wqy-microhei` | ✅ 2026-12-24 QEMU 桌面台架：真实装包 + 真实 `configure_desktop_im` + 目标盘冷启动 → SDDM 自动登录 Plasma Wayland，KRunner 实测 `nihao` → 你好，29 项全 PASS（`~/qorch-work/vm-desktop/kde-report.txt`、`kde-1.png`、`typing/kde-fresh-typing-*.png`）；未走完整 live 向导 / 扫码 |
| GNOME | `gdm`（服务 `gdm`） | `gnome gdm pipewire-pulse fcitx5-im fcitx5-chinese-addons noto-fonts-cjk wqy-microhei` | ✅ 2026-12-24 QEMU 桌面台架：真实装包 + 真实 `configure_desktop_im` + 目标盘冷启动 → GDM 自动登录 GNOME 51.2 Wayland，dconf 抑制欢迎导览，fcitx 诊断 / 云拼音通知为 0（`notify_method_calls: 0`），43 项全 PASS（`gnome-report.txt`、`gnome-1.png`）；新目标盘保留 VM 实测 `gnome-text-editor` 中 `nihao` → 你好（`typing/gnome-fresh-typing-*.png`）；边界同上 |
| Xfce4 | `lightdm-gtk-greeter`（服务 `lightdm`） | `xfce4 lightdm pipewire-pulse fcitx5-im fcitx5-chinese-addons noto-fonts-cjk wqy-microhei` | ✅ 2026-12-23 QEMU live 完整安装 + 目标盘冷启动进 Xfce4 中文桌面 |
| 保持命令行 | 无 | 无桌面包 | ⬜ 冷启动进 tty9 lvgl 中文首屏 + 首启出码（未完整安装复验） |

**B 路径各轮通用检查：**
- [ ] `multi-user.target.wants` 只有 NetworkManager / remote-fs（无 lvgl / firstboot 单元）——桌面路径
- [x] KDE 路径：`/etc/environment` 只有 `XMODIFIERS=@im=fcitx`；`kwinrc` 的 `[Wayland] InputMethod` 指向
      `fcitx5-wayland-launcher.desktop`；用户级 fcitx5 自启项隐藏（由 KWin 虚拟键盘拉起）；2026-12-24 台架复验
- [x] GNOME 路径：`/etc/environment` 有 `XMODIFIERS=@im=fcitx`、`QT_IM_MODULE=fcitx`、
      `QT_IM_MODULES=wayland;fcitx`，不设全局 `GTK_IM_MODULE`；用户级 fcitx5 自启启用；
      GDM 自动登录 `/etc/gdm/custom.conf`；系统 dconf 写 `welcome-dialog-last-shown-version='51.2'`；
      `~/.config/fcitx5/conf/notifications.conf` 隐藏 Wayland 诊断通知（2026-12-24 台架复验）
- [x] Xfce4 路径：`/etc/environment` 有 `GTK_IM_MODULE=fcitx`、`QT_IM_MODULE=fcitx`、
      `XMODIFIERS=@im=fcitx`、`INPUT_METHOD=fcitx` 四行；用户级 fcitx5 自启启用（2026-12-23 QEMU 真装 + 冷启动）
- [x] `~/.config/fcitx5/profile` 有默认拼音组；`~/.config/fcitx5/conf/pinyin.conf` 写 `FirstRun=False`
      关闭首次“启用云拼音”提示（2026-12-24 台架复验）
- [x] 中文能打字（`nihao` → 你好）：Xfce4 2026-12-23 已验；GNOME 2026-12-24 新目标盘保留 VM 的
      `gnome-text-editor` 中实测候选与上屏（`typing/gnome-fresh-typing-1-candidate.png`、
      `gnome-fresh-typing-2-committed.png`）；KDE 同轮保留 VM 的 KRunner 搜索框实测候选与上屏
      （`typing/kde-fresh-typing-2-candidate.png`、`kde-fresh-typing-3-committed.png`）
- [x] GNOME 用 `gdm`；Xfce 的 `lightdm` 同时装 `lightdm-gtk-greeter`——`provider/plan.sh` 已注入，
      `tests/test_plan_desktop.py` 锁定 KDE/ GNOME/ Xfce 的 greeter 与服务契约

## C. 忘拔 U 盘仍回 live（✅ 2026-12-22 已真机验过）

**根因（已定位并修复）**：完成页原来调用 `prefer_disk_boot`，它挑不到 EFI 项时只 warn、不建项；
含建项 + BootOrder 逻辑的 `stage_boot_installed` 是从没被调用的孤儿函数。
`f4ec532` 已把建项逻辑合入 `prefer_disk_boot` 并删掉孤儿函数。

**2026-12-22 结果**：✅ 通过。台架限制是 live 用 `-kernel` 直起，in-guest 重启必然回 live，不能当判据；
故按真实等价做法验——装完 NVRAM 已是 `BootNext: 0002 / BootOrder: 0002,0003,0000,0001`，
不带 `-kernel`、介质（ISO + Ventoy 数据盘）全在场、沿用同一 OVMF_VARS 冷启动，让固件自己选：
`BdsDxe: loading Boot0002 "Linux Boot Manager" from HD(1,GPT,629AE967-…)/\EFI\systemd\systemd-bootx64.efi`
→ 直接进硬盘 KDE；拔盘再开（BootNext 已消费）仍进系统（SDDM 中文登录页）。
⚠️ 本轮固件里已有 archinstall 建的条目，走的是「已有条目 → 写 BootNext/BootOrder」分支，
**新建 `qorch` 条目的分支未覆盖**。证据见 `shots/05`、`shots/06`、`shots/07`、`files/efibootmgr-before-coldboot.txt`。

- [x] 真装完成后，**故意不拔 U 盘**直接重启
- [x] 判据：直接进硬盘新系统，**不再回 Ventoy live 的 03/13**
- [x] 日志确认：`BdsDxe: loading Boot0002 … from HD(1,GPT,…)`
- [x] 拔盘再开一次机：仍能进系统（BootOrder 已改，不靠 BootNext）
- [ ] 新建 `qorch` 条目分支（固件无现成条目时 `efibootmgr -c`）——本轮未覆盖，下轮可构造

## D. 首启与中文（需真机）

- [ ] 命令行路径：首启 `doubao-firstboot.service` 出码，`/tmp/qr.png` 出现 → lvgl 画卡 → 扫码
- [ ] 扫码后 `doubao auth status` 报用户 ID，`doubao -p "…"` 返回 OK
- [ ] 目标系统跑 `tests/zh-verify.sh`（`./zh-verify.sh /`），全 PASS
- [x] `qorch-ui` 真机 tty 渲染：无方块、心跳点在动（✅ 2026-12-22，`shots/01`、`shots/03`）
- [x] **KDE 路径 · ksecretd 不崩（2026-12-24 QEMU 桌面台架复验；Xfce4 不适用）**：
      全新安装的 KDE 目标盘里 `~/.local`、`~/.local/share`、`~/.local/share/kwalletd` 属主均 1000:1000；
      冷启动后 ksecretd 进程存活，dbus 激活返回正常，journal 无 `pam_kwallet5: Couldn't create directory` /
      `ksecretd: Cannot create wallet save location!`。证据 `~/qorch-work/vm-desktop/kde-report.txt`。
      边界：台架是真实装包 + 真实 `configure_desktop_im` + 目标盘冷启动，未重走完整 live 向导 / 扫码；
      Xfce4 + lightdm 没有 kwallet，此条不适用。
- [x] **KDE / GNOME 路径 · fcitx Wayland 诊断弹窗与云拼音提示（2026-12-24 QEMU 桌面台架复验；Xfce4 不适用）**：
      KDE `/etc/environment` 只留 `XMODIFIERS=@im=fcitx`，`kwinrc` 指向 `fcitx5-wayland-launcher.desktop`
      并启用 KWin 虚拟键盘；GNOME 用 GDM，`/etc/environment` 写 XMODIFIERS/QT_IM_MODULE/QT_IM_MODULES，
      不设全局 `GTK_IM_MODULE`；系统级 dconf 标记欢迎导览已看；`~/.config/fcitx5/conf/notifications.conf`
      用上游 vector 格式 `[HiddenNotifications]` / `0=wayland-diagnose-gnome` 隐藏诊断通知；
      `~/.config/fcitx5/conf/pinyin.conf` 写平铺键 `FirstRun=False` 关闭首次“启用云拼音”提示。
      两桌面台架报告 `notify_wayland_diag_lines: 0`、`notify_cloudpinyin_lines: 0`、`notify_method_calls: 0`；
      GNOME 新目标盘保留 VM 实测 `gnome-text-editor` 中 `nihao` 候选并上屏“你好”，KDE 同轮保留 VM
      实测 KRunner 搜索框 `nihao` 候选并上屏“你好”（`typing/`）。⚠️ GNOME Shell 总览 / 活动搜索的输入候选需
      kimpanel 扩展，Arch 官方仓库未提供，未打包第三方扩展；台架未走完整 live 向导。

## E. 显卡驱动（QEMU 验不了，需真机）

- [ ] 有独显的机器跑一轮，`gfx_driver` 按 GPU 选对（TU/GA/AD/GB → nvidia-open；Pascal/认不出 → nouveau）
- [ ] 实机拉包成功、进桌面驱动生效
- [ ] QEMU 虚拟 GPU 拿不到真厂商名，此项**无法在虚拟机里验**

## 附录：QEMU 台架复用踩坑与 CI 判定（2026-12-23）

给要复用 `scripts/test/` 台架的人，三条各一句：

- **QMP 截图超时**：QMP 连接的第一条消息是 greeting，里面没有 `return` / `error`；必须先单独读掉 greeting，再循环等到 `return` / `error`。socket 超时 10 秒、每次调用一条连接，调用前先等 qmp socket 文件就绪（`scripts/test/qmp-shot.py` 已按此修）。
- **OVMF 变量盘复用**：每次全新安装都从 `OVMF_VARS.4m.fd` 模板新拷一份独立 VARS；安装和随后的冷启动必须复用同一份，不要跨桌面/跨轮沿用旧 VARS。
- **`-kernel` 与引导顺序**：`-kernel` 直起会绕过固件 BootOrder/ESP 启动。真实冷启动要同时去掉 `-kernel`、ISO 和 Ventoy 数据盘，只留目标盘 + 同一份 OVMF vars；`-kernel` 和 Ventoy 盘同时在场时只验证 live 链，固件引导顺序（忘拔盘 BootNext/BootOrder）要另跑不带 `-kernel` 的介质在场冷启动。
- **安装结束 marker 竞态**：guest 写完安装 OK marker 后很快 `poweroff`，宿主机轮询可能先看到 QEMU 退出而漏掉串口末行；QEMU 退出后要再 grep 一次 `$INSTALL_SERIAL` 的 marker，不能只信循环里读到的最后一行。
- **桌面首启静音与打字**：fcitx 的 GNOME Wayland 诊断提示用 `[HiddenNotifications]` 子节 `0=wayland-diagnose-gnome`（vector 落盘是数字键，不是逗号列表）；首次“启用云拼音”提示由 `~/.config/fcitx5/conf/pinyin.conf` 的平铺键 `FirstRun=False` 关掉；GNOME 用 GDM 自动登录可避免 LightDM 下的锁屏警告。
- **`tests/zh-verify.sh` 在 CI 的判定**：它检查的是 live/target 根里的字体、locale、UI 单元，在宿主机直接跑当然会 FAIL，不能当代码回归。CI 不跳过它，跑 `bash tests/zh-verify.sh --self-test`：在临时根上同时验「完整根 → PASS」与「缺项 → FAIL」两路（7 项），结果可判定、不依赖开发机环境。

## 收尾

- [ ] 每轮截图 / 日志 / 上面各文件归入证据目录
- [ ] 更新 README 状态表：把本轮通过的 ⬜ 改为 ✅ 并注明日期与证据路径
- [ ] 更新 release notes 的「未闭环」清单，只保留仍未验的

## 当前未闭环项速查（填表用）

> 状态截至 2026-12-24（含 2026-12-22 dorch 首轮记录与 2026-12-24 qorch KDE / GNOME 桌面台架）
> 证据目录：`~/darch-work/qorch-verify/2026-12-22-kde-01/`、`~/qorch-work/vm-desktop/`。

| 项 | 状态 | 本轮证据 |
|---|---|---|
| 向导端到端 + seal 真装复核 | ✅ | 2026-12-22 dorch 记录：`files/target-disk-evidence.txt`（`seal=ok 2026-12-22T08:21:45+00:00`）、A8 五件齐全 |
| KDE 桌面路径 | ✅（台架） | 2026-12-24 真实装包 + 真实 `configure_desktop_im` + 目标盘冷启动：SDDM/Plasma Wayland、`ksecretd` 存活、欢迎中心抑制、fcitx 通知 0、KRunner 实测中文打字；29 项全 PASS（`vm-desktop/kde-report.txt`、`typing/kde-fresh-typing-*.png`）。边界：未走完整 live 向导 / 扫码 |
| GNOME 桌面路径 | ✅（台架） | 2026-12-24 真实装包 + 真实 `configure_desktop_im` + 目标盘冷启动：GDM 自动登录、GNOME 51.2 Wayland、系统 dconf 抑制 Tour、无锁屏警告、fcitx 诊断/云拼音通知 0（`notify_method_calls: 0`）、`gnome-text-editor` 实测 `nihao` → 你好；43 项全 PASS（`vm-desktop/gnome-report.txt`、`typing/gnome-fresh-typing-*.png`）。边界同上 |
| Xfce4 路径 | ✅ | 2026-12-23 qorch QEMU 完整安装（archinstall 无错、seal=ok）+ 目标盘冷启动进中文桌面；见 README / release notes |
| 保持命令行路径 | ⬜ | 未跑 |
| KDE / GNOME 的 qorch live 向导 + 扫码全链路 | ⬜ | 2026-12-24 台架只覆盖真实装包、真实 IM 配置与目标盘冷启动，未重走 live 向导 / 扫码 / archinstall |
| 忘拔 U 盘进硬盘 | ✅ | 2026-12-22 dorch 记录：`shots/05/06/07`、`files/efibootmgr-before-coldboot.txt`、`logs/serial-*`；⚠️ 仅覆盖「已有条目→写 BootNext」分支 |
| 首启扫码 + zh-verify 真机 | ⬜ | 未跑 |
| gfx 实机拉包 | ⬜ | QEMU 验不了 |
| UI 真机 tty 渲染 | ✅ | 2026-12-22 dorch 记录：无方块、心跳在动；`shots/01`、`shots/03` |
| ksecretd 首启崩溃 | ✅（KDE 路径，Xfce 不适用） | 2026-12-24 台架：属主 1000:1000、进程存活、dbus 激活正常、无权限错误；`vm-desktop/kde-report.txt` |
| fcitx「Wayland 诊断」弹窗 / 云拼音提示 | ✅（KDE / GNOME 路径，Xfce 不适用） | 2026-12-24 台架：两桌面 `notify_wayland_diag_lines: 0`、`notify_cloudpinyin_lines: 0`、`notify_method_calls: 0`；GNOME `gnome-text-editor`、KDE KRunner 均实测中文打字（`typing/`）；GNOME Shell 总览候选需 kimpanel（未打包） |
