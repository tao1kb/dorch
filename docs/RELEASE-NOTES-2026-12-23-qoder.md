# qorch · qoder 分支发布说明（2026-12-23，2026-12-24 补记）

**一句话：用官方 Arch live 启动，跟着屏幕点几下，重启就是一台能进中文桌面的 Arch；登录一次 qoderclicn，新系统里直接接着用。**

发布位置：[`tao1kb/dorch` 的 `qoder` 分支](https://github.com/tao1kb/dorch/tree/qoder)。
qorch 从 dorch 派生，保持独立 git 历史，不合并上游 `master` / `cbrch`。

## 这是什么

qorch 是一个把 Arch Linux 装进硬盘的轻量安装器，不自建 ISO，也不预置 rootfs：

- **引导**：Ventoy 里放官方 Arch live ISO，菜单按 F6 选 qorch，开机由 `systemd.run` 注入 U 盘上的 `QORCH/` 目录。
- **向导**：tty9 上用 lvgl 画界面，中文交互；tty1 只收日志，tty2 留 root shell 兜底。
- **AI 引擎**：单引擎 `qoderclicn`（Qoder CN CLI）1.2.4。运行时不在 U 盘里，登录阶段现场拉取官方原生二进制并校验 sha256。
- **安装**：模型直出 `archinstall` 配置，脚本补齐机械字段、过校验门禁、做配置封口，最后由 `archinstall` 真装。
- **收尾**：桌面路径直接进 Xfce4 / KDE / GNOME；「保持命令行」路径保留 lvgl 首启出码。qoderclicn 二进制与登录配置会一起搬进新系统。

## 这一版带来了什么

### 1. 单引擎 qoderclicn 1.2.4

不再依赖 node/npm，也不需要 API Key。用户本人扫 `qoderclicn login` 的 device-flow 二维码，授权 URL 不落日志、不写 Ventoy 盘。下载过程显示已下大小、速度和 ETA，校验失败就停。

### 2. 装完就能继续用 qodercn

- 目标系统带 `/opt/qoder-cli/qoderclicn`，并建好 `qodercn`、`qorch-cli` 两个命令名。
- live 里扫码后的登录配置会复制到 `/home/arch/.qoder-cn`（0700、go-rwx，清掉 tmp/logs/凭据事务锁），目标机不用再扫一次码。
- 默认界面语言写入 `~/.qoder-cn/settings.json` 的 `ui.language=zh-CN`，同时保留用户自己显式设过的语言和其它设置。
- 提供 `qodercn-web` 与桌面入口「Qoder 网页 / 手机远程」，需要时手动启动 `qoderclicn remote-control`，不自动常驻，也不额外装浏览器。

### 3. 中文从安装界面贯穿到目标桌面

确认页不再把分区表和包名铺一屏，而是给出 5 行左右的人话摘要：用哪块磁盘、启动/系统分区、桌面/登录/输入法/语言、电脑名/时区/账号、软件包数量与类别。目标系统固定 `LANG=zh_CN.UTF-8`，桌面带中文输入法，qodercn 交互界面默认简体中文。

### 4. 轻量 Xfce4 路径跑通

Xfce4 桌面、`lightdm`、`fcitx5` 中文输入法完整安装，装完只接固件 + 目标盘冷启动即可进入中文桌面；桌面路径跳过 lvgl 首启单元。

### 5. 省流量，也如实报进度

- 校验过的 qoderclicn 安装包可缓存在 Ventoy 数据盘 `QORCH/cache`，同一张盘下次装机复用；每次复用前重新校验 sha256，坏缓存重下，空间不足退回 tmpfs。
- 准备依赖、拉 qoderclicn、安装阶段 pacman 都有下载进度、速度与预计剩余时间。
- 删除了早期残留的 9p 宿主共享与旧引擎、旧二维码脚本。

## 验证到哪一步

以下在 QEMU 中实测通过（2026-12-23）：

- `qoderclicn 1.2.4` 现场下载 → 扫码登录 → 模型起草配置 → 校验全 PASS → `archinstall --dry-run` 通过。
- Xfce4 完整安装写入 `/dev/vdb`，archinstall 报 `Installation completed without any errors`，配置封口复核 `seal=ok`。
- 目标盘 `/opt/qoder-cli/qoderclicn` 与 live 二进制 sha256 一致，`--version` 报 1.2.4；machine 记录、Xfce4、lightdm、`zh_CN.UTF-8` 齐全。
- 仅接 OVMF + 目标盘冷启动，截图确认进入 Xfce4 中文桌面；另外保留 dorch 时期的 KDE 真装与冷启动记录。
- 目标机 `qodercn status --output json` 返回 `logged_in:true`，登录配置免二次扫码复用。
- 隔离 HOME 下实测 `ui.language=zh-CN` 让交互 TUI 显示中文；安装向导修改、登录收尾、包注入、locale、UI 过滤、下载进度等单测全过。

### 2026-12-24 补记：KDE / GNOME 桌面台架复验

以下走独立桌面台架（真实装包 + 真实 `configure_desktop_im` + 目标盘不带介质冷启动），不是 qorch live 向导全链路：

- **KDE**：20 GiB 目标盘真实装包，SDDM 自动登录 Plasma Wayland；`/etc/environment` 仅 `XMODIFIERS`，`kwinrc` 指向 `fcitx5-wayland-launcher.desktop`；欢迎中心已抑制；`~/.local/share/kwalletd` 属主 1000:1000、`ksecretd` 存活且无权限错误；fcitx 诊断与云拼音通知为 0（`notify_method_calls: 0`）；KRunner 实测 `nihao` 候选并上屏“你好”；29 项检查全 PASS。
- **GNOME**：20 GiB 目标盘真实装包，改用 GDM 自动登录 GNOME 51.2 Wayland（避开 LightDM 下的锁屏警告）；系统 dconf 标记欢迎导览已看，无 `gnome-tour`；`/etc/environment` 不设全局 `GTK_IM_MODULE`；fcitx 通知配置隐藏 Wayland 诊断，`pinyin.conf` 写 `FirstRun=False` 关闭首次“启用云拼音”提示，两通知计数均为 0；`gnome-text-editor` 实测 `nihao` 候选并上屏“你好”；43 项检查全 PASS。
- `tests/test_desktop_im.sh` 新增三桌面输入法配置契约（36/36），`tests/zh-verify.sh --self-test` 覆盖临时根 7/7；证据（报告、截图、打字截图 `typing/`）在 `~/qorch-work/vm-desktop/`。
- 边界：GNOME Shell 总览 / 活动搜索输入候选依赖 kimpanel 扩展，Arch 官方仓库未提供，未打包第三方扩展。

边界和还没验的，照实写：

- 没在真实硬件 + 真实 Ventoy U 盘上做过冷启动，也没在真盘上复验安装包缓存（QEMU 等价路径和本地 HTTP 单测已过）。
- 「保持命令行」路径尚未完整安装复验，目标机首启出码待 VM/实机复验；KDE / GNOME 只验到上述桌面台架，qorch live 向导里的扫码、模型起草、archinstall 与 bundle 全链路尚未在这两条桌面路径重跑。
- 含默认中文配置的新 payload 还未做一次全新安装后的 TUI 中文实机核验（隔离 HOME 已验证配置生效）。
- `qodercn-web` 的 remote-control 实际配对与网页/手机端远程执行未验。
- `gfx_driver` 只到字段级单测，真机显卡拉包未验。
- 「忘拔 U 盘」分支里，新建 EFI 条目那条路径未覆盖；现验证的是固件已有条目时写 `BootNext` / `BootOrder`。
- 真机首启扫码是人工值守验证，不宣称全自动。

## 怎么拿

**直接下载成品包**：打开 [Releases](https://github.com/tao1kb/dorch/releases/latest)，下载 `qorch-ventoy-<版本>-with-iso.tar.gz`（约 1.3 GiB，官方 live ISO 已打在内）或 `qorch-ventoy-<版本>.tar.gz`（约 0.6 MB，只含 payload），解压到 Ventoy 数据盘根目录即可。

也可以自己打（或换月度 ISO 时重打）：

```sh
git clone https://github.com/tao1kb/dorch.git
cd dorch
git switch qoder

# 生成 Ventoy 外挂目录 payload/ventoy/QORCH/ + 按实际 ISO 填好的 payload/ventoy/ventoy_grub.cfg
./scripts/make-ventoy-payload.sh --iso /path/to/archlinux-*-x86_64.iso

# 或打成一键包 dist/qorch-ventoy-<版本>.tar.gz，解压到 Ventoy 数据盘根目录即可（加 --with-iso 连 ISO 一起带）
./scripts/make-ventoy-payload.sh --iso /path/to/archlinux-*-x86_64.iso --bundle
```

把生成的 `QORCH/` 目录和官方 Arch live ISO 放到 Ventoy 数据盘根目录，把生成的 `payload/ventoy/ventoy_grub.cfg` 放到 Ventoy 数据盘 `/ventoy/ventoy_grub.cfg`（用 `--bundle` 时整个包解压到数据盘根目录即可，不用手工摆）；启动时按 F6 选 qorch。换新月度 ISO 时用新 ISO 重跑上面这条脚本即可：菜单由模板 `ventoy_grub.cfg.in` 生成，启动参数走 `search` + `probe` + `img_dev`/`img_loop`（与 ISO 自带 `boot/grub/loopback.cfg` 同款），不再写死 ISO 文件名或 `archisosearchuuid`。一步步的操作见仓库根目录 `README.md` 的「怎么用」；状态与证据索引见 `README.md`、`docs/ENGINES.md` 与 `docs/QORCH-FORK.md`。

## 凭据与边界

- 仓库和镜像不预置任何 token 或凭据；扫码由使用者本人完成。
- 登录配置只留在 live 的 tmpfs 与目标用户家目录，权限 0700 / go-rwx；不写日志、不进仓库、不写 Ventoy 缓存目录。
- 安装整盘擦除（`wipe=true`），写盘前必须过校验、`archinstall --dry-run`、确认页和配置封口；没有跳过开关，请先备份数据。
- qorch 不是 Arch Linux 官方项目，与第三方 CLI / App 提供方也无隶属、赞助或背书关系。
