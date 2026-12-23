# qorch 端到端真装验收清单

> 用途：把 README / release notes 里散落的「未闭环」项，整理成一份**照着跑就能验收**的清单。
> 每轮真装复制一份，逐条填判据与证据落点；填完即知哪些能写成「已验」。
> 本清单只讲**怎么验**，不讲代码怎么改。代码状态以仓库当前 HEAD 为准。
>
> **记号**：`[ ]` 待验 / `[x]` 当场验过、证据文件在手。
> 只有 `[x]` 且证据在，才允许把 README 状态表里的 ⬜ 改成 ✅ —— 没证据的 ✅ 就是撒谎。
> 本页由豆包整理，最后更新 2026-12-22。

## 2026-12-22 首轮结果（KDE，HEAD `f4ec532`）

证据目录 `~/darch-work/qorch-verify/2026-12-22-kde-01/`（含 `run-meta.md` 逐条判据、
`disk.qcow2`、三个 `harness/` 台架脚本）。本轮**已验三项、新暴露两个 bug**：

| 项 | 状态 | 本轮证据 |
|---|---|---|
| A 向导端到端 + seal 复核 | ✅ | `files/target-disk-evidence.txt`：`seal=ok 2026-12-22T08:21:45+00:00`；A8 五件齐全；系统能引导进桌面 |
| C 忘拔 U 盘进硬盘 | ✅ | 介质全在场、不用 `-kernel` 冷启动，`BdsDxe: loading Boot0002 "Linux Boot Manager" from HD(1,GPT,…)` → 直接进 KDE；拔盘再开仍进系统。`shots/05`、`shots/06`、`shots/07`、`files/efibootmgr-before-coldboot.txt` |
| UI 真机 tty 渲染 | ✅ | 无方块、心跳在动；`shots/01`、`shots/03` |
| ksecretd 首启崩溃 | ⬜ 待复验 | 本轮仍崩两次（pid 930/943，SIGABRT+core），根因查实为 chown 时机；`HEAD 45eae97` 已改代码，下一轮全新安装首登后核对 |
| fcitx「Wayland 诊断」弹窗 | ⬜ 未闭环 | 本轮仍弹；只做归因（触发源更像 `/etc/environment` 的 `GTK_IM_MODULE`/`QT_IM_MODULE`），**未改代码**——改的是中文输入路径，需真装+中文复验 |

**C 节覆盖边界**：本轮固件里 archinstall 已建好 `Boot0002`，走的是「已有条目 → 写 BootNext/BootOrder」
分支；**新建 `qorch` 条目的分支未覆盖**。A 节若干截图（A3/A5/A6 原始串）随装后重启被覆盖，
改用盘上证据：`pacman.log` 08:15:44→08:21:44（6 分 00 秒）、778 条 `[ALPM] installed`。

> 注意：本轮 ksecretd 的修法是父提交 `f4ec532` 之后的新提交 `45eae97`；
> 上面 A/C/UI 三项是在 `f4ec532` 上验的，`45eae97` 只动了 ksecretd 的 chown 与 README 口径，
> 不影响这三项结论。下一轮复验见 D 节。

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

## B. 桌面三路径（KDE 已验，其余三条）

代码映射在 `provider/plan.sh:442-452`，三条都写了 greeter / 包 / services，**但只有 KDE 真机跑过**。
每条独立跑一轮，判据如下：

| 选项 | 期望 greeter | 期望包 | 通过判据 |
|---|---|---|---|
| GNOME | `lightdm` | `gnome lightdm fcitx5-im …` | 冷启动进 lightdm → GNOME，中文、fcitx5 可打字 |
| Xfce4 | `lightdm` | `xfce4 lightdm fcitx5-im …` | 冷启动进 lightdm → Xfce4，中文、fcitx5 可打字 |
| 保持命令行 | 无 | 无桌面包 | 冷启动进 tty9 lvgl 中文首屏 + 首启出码 |

**B 路径各轮通用检查：**
- [ ] `multi-user.target.wants` 只有 NetworkManager / remote-fs（无 lvgl / firstboot 单元）——桌面路径
- [ ] `/etc/environment` 有 `GTK_IM_MODULE=fcitx` 等四行
- [ ] `~/.config/fcitx5/profile` 有默认拼音组
- [ ] 中文能打字（`nihao` → 你好）
- [ ] **GNOME/Xfce 的 `lightdm` 是否装了 greeter 包**——`plan.sh` 只加 `lightdm`，未加 `lightdm-gtk-greeter`；
      若进不去登录页，先查 `pacman -Q lightdm-gtk-greeter`，这是静态发现的疑点，本轮确认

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
- [ ] **ksecretd 不崩（⬜ 待复验）**：本轮 2026-12-22 全新安装仍崩两次（pid 930/943，SIGABRT+core）。
      判据：首登后 journal 无 `pam_kwallet5: Couldn't create directory …/kwalletd because: 13-权限不够`
      与 `ksecretd: Cannot create wallet save location!` 两行；`~/.local`、`~/.local/share` 属主均为 1000:1000。
      根因：`stage_bundle` locale/输入法段的 `chown -R 1000:1000 $HOME` 跑时 `~/.local` 还不存在，
      随后 CLI 段 root `install -d` 又把它建成 root:root。`45eae97` 已在该 `install -d` 后补
      `chown 1000:1000 ~/.local ~/.local/share`，代码已改、**未复验**。
- [ ] **fcitx「Wayland 诊断」弹窗不再出现（⬜ 未闭环，未改代码）**：本轮 2026-12-22 全新安装仍弹。
      盘上 `kwinrc` 的 `[Wayland] InputMethod` 已写、`/etc/environment` 四行也齐，弹窗照旧。
      弹窗文案「检测到设置了 GTK_IM_MODULE 和 QT_IM_MODULE 而且 Wayland 输入法前端正在正常工作」，
      触发源更像 `/etc/environment` 那两行（Wayland 前端已工作，GTK/QT_IM_MODULE 多余），与 kwinrc 无关。
      **本轮只归因、未改代码**：改中文输入路径，删错可能让中文打不出来，须真装+中文复验后才敢动。

## E. 显卡驱动（QEMU 验不了，需真机）

- [ ] 有独显的机器跑一轮，`gfx_driver` 按 GPU 选对（TU/GA/AD/GB → nvidia-open；Pascal/认不出 → nouveau）
- [ ] 实机拉包成功、进桌面驱动生效
- [ ] QEMU 虚拟 GPU 拿不到真厂商名，此项**无法在虚拟机里验**

## 收尾

- [ ] 每轮截图 / 日志 / 上面各文件归入证据目录
- [ ] 更新 README 状态表：把本轮通过的 ⬜ 改为 ✅ 并注明日期与证据路径
- [ ] 更新 release notes 的「未闭环」清单，只保留仍未验的

## 当前未闭环项速查（填表用）

> 状态截至 2026-12-22 首轮（HEAD `45eae97`）。证据目录 `~/darch-work/qorch-verify/2026-12-22-kde-01/`。

| 项 | 状态 | 本轮证据 |
|---|---|---|
| 向导端到端 + seal 真装复核 | ✅ | `files/target-disk-evidence.txt`（`seal=ok 2026-12-22T08:21:45+00:00`）、A8 五件齐全 |
| GNOME 路径 | ⬜ | 未跑 |
| Xfce4 路径 | ⬜ | 未跑 |
| 保持命令行路径 | ⬜ | 未跑 |
| 忘拔 U 盘进硬盘 | ✅ | `shots/05/06/07`、`files/efibootmgr-before-coldboot.txt`、`logs/serial-*`；⚠️ 仅覆盖「已有条目→写 BootNext」分支 |
| 首启扫码 + zh-verify 真机 | ⬜ | 未跑 |
| gfx 实机拉包 | ⬜ | QEMU 验不了 |
| UI 真机 tty 渲染 | ✅ | 无方块、心跳在动；`shots/01`、`shots/03` |
| ksecretd 首启崩溃 | ⬜ | 本轮仍崩两次；`45eae97` 已改 chown 时机，**待下轮全新安装复验** |
| fcitx「Wayland 诊断」弹窗 | ⬜ | 本轮仍弹；只归因（`/etc/environment` 疑似触发源），**未改代码** |
