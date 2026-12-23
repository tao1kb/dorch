# 官方 live + Ventoy 这条路上踩过的坑

这份文档记的是「官方 Arch live ISO + Ventoy 外挂 payload」这条路上，一个个用真机撞出来的坑。
**每一条都在 QEMU 里复现过**，不是推演，也不是"据说"。

> **怎么读这份文档。** 由豆包整理，事实与报错原文以当时的实测记录为准，最后更新 2026-12-22。
>
> - 每条都按 **症状 → 根因 → 改法** 排。先看症状对不对得上你眼前的画面，再决定要不要往下读。
> - **报错原文、路径、版本号、字节数一律照抄**，不改一个字 —— 它们是查得到的证据，改了就查不到了。
> - 编号沿用原样，包括 7–10 的空洞：不重排，免得早先的对话和记录里"第 16 条"指向别处。
> - 只有真验过才写进"改法"。没验的会明写"待办"。

## 索引

| # | 一句话 |
|---|---|
| [1](#1-官方-releng-live-不带-dialog) | 官方 live 没有 `dialog`，向导起不来 |
| [2](#2-官方-live-到-multi-user-后-dbus--systemd-logind-没起) | dbus 没起，archinstall 只写了 512M ESP |
| [3](#3-archinstall-的-_verify_service_stop-没有超时) | 无限等 NTP，卡 20 分钟零 IO |
| [4](#4-mnt-三方争用) | 三样东西抢 `/mnt`，文件写到错设备 |
| [5](#5-systemdrun-里起的后台进程会被-cgroup-回收) | oneshot 一退，向导就死 |
| [6](#6-console-上中文必然显示成-) | 控制台字体没有中文，怎么设 locale 都是 `?` |
| [11](#11-after-不会拉起依赖) | `After=` 只排序不拉依赖，dbus 从没起来过 |
| [12](#12-mcopy--o-覆盖同名文件会静默截断到簇边界) | 5896 字节写成 4096，不报错 |
| [13](#13-渲染器把全角字符的占位格也填了背景) | 「你好」显示成「」好」 |
| [14](#14-archinstall-的两个卡死是官方-known-issues) | 两个"卡死"是官方已知问题，不是玄学 |
| [15](#15-systemd-service-里没有-homecli-会误报登录成功) | 没有 HOME，CLI 会给你一个假的"登录成功" |
| [16](#16-archinstall-45--btrfs-子卷只建卷不落盘) | 子卷建了但空着，开机卡 `no /sbin/init` |
| [17](#17-btrfs-写入不-sync重启后变-0-字节) | 不 sync，重启后文件归零 |
| [18](#18-install1-写出-0-字节文件) | `install(1)` 在这台机器上写出 0 字节 |
| [19](#19-解绑-fbconvtcon1会让所有-vt-一起死) | 解绑 fbcon，所有 VT 全黑且救不回来 |
| [20](#20-目标系统接-lvgl-的最小集合已验证) | 目标系统只要四样东西就能出 lvgl 页 |
| [21](#21-两块盘同名脚本改的是-disk2启的却是-disk3) | 改的是 disk2，启的是 disk3 |
| [22](#22-目标系统有-lvgl-页却没有会出码的人) | 页有了，没人去触发登录 |
| [23](#23-系统-locale-是中文tty-满屏-双语契约2026-12-20-落地) | 中文 locale 把 TTY 打成 `?`，双语契约的由来 |

## 1. 官方 releng live 不带 `dialog`

**症状**：`dorch-wizard` 的界面全靠 dialog，官方 live 里 `dialog: command not found`。

**根因**：自建 ISO 时 `packages.x86_64` 里有 dialog，换成官方 ISO 后这个前提没了。

**改法**：`payload/ventoy/prepare-live.sh` 在网络就绪后
`pacman -Sy --noconfirm --needed nodejs dialog`。

## 2. 官方 live 到 multi-user 后 `dbus` / `systemd-logind` 没起

**症状**：`systemctl is-system-running` = `running`、`--failed` 为空，看起来一切正常，但：

```
ls /run/dbus/           -> No such file or directory
systemctl is-active dbus dbus-broker systemd-logind -> inactive x3
```

**后果**：archinstall 在 device modifications 之后调 `timedatectl`，直接抛

```
archinstall.lib.exceptions.SysCallError: ['/usr/bin/timedatectl', 'show',
  '--property=NTSynchronized', '--value'] exited with code [1]:
  Failed to connect to system scope bus via local transport: No such file or directory
```

盘上只写了 512M ESP，btrfs 分区一个都没建。

**改法**：`prepare-live.sh` 里显式 `systemctl start dbus.service`。（后来这一条升级成服务依赖，见第 11 条。）

## 3. archinstall 的 `_verify_service_stop()` 没有超时

`/usr/lib/python3.14/site-packages/archinstall/lib/installer.py:193`

```python
if not skip_ntp:
    while True:
        time_val = SysCommand('timedatectl show --property=NTSynchronized --value').decode()
        if time_val and time_val.strip() == 'yes':
            break
        time.sleep(1)
```

**症状**：QEMU / 无外网 / NTP 不通的环境里 `NTSynchronized` 永远是 `no`，
**安装会停在写盘中途，零 IO，没有任何超时提示**（实测卡 20 分钟无进展）。

**根因**：这个 `while True` 没有出口。

**改法**：必须加 `--skip-ntp --skip-wkd`（`args.py:57` 的 CLI 开关）。
不是性能优化，是能不能装完的问题。

## 4. `/mnt` 三方争用

三样东西都要 `/mnt`：

- archinstall 的安装根固定是 `/mnt`
- Ventoy 盘最初挂 `/mnt`
- wizard 的 `stage_bundle` 也挂 `/mnt/dorch`

**后果**：三者叠在一起，btrfs 子卷会覆盖在 Ventoy 的挂载点上，文件可能写到错误设备。

**改法**：Ventoy 改挂 `/run/ventoy`（`systemd.mount-extra=LABEL=Ventoy:/run/ventoy:vfat`），
wizard 的 bundle 用独立挂载点 `/tmp/doubao-target`。

## 5. `systemd.run` 里起的后台进程会被 cgroup 回收

**症状**：`systemd.run=/run/ventoy/DORCH/boot.sh` 是 oneshot。在它里面
`openvt -c 1 ... &` 起的向导，unit 一退出就被杀，`ps` 里什么都看不到。

**改法**：向导装成 `dorch-console.service` 再 `systemctl start --no-block`，
并且该 service 必须 `After=basic.target`（dbus 在 `basic.target` 里）。

## 6. console 上中文必然显示成 `?`

**症状**：dialog/bash 输出中文，全是 `?`。

**根因**：内核 console 字体（`default8x16` 等）不含 CJK 字形。这不是编码问题，`LANG` 怎么设都没用。

**当时的做法**：wizard 的界面文案全英文。
要真正显示中文，得走 framebuffer + 自带 TrueType 字体渲染（见 TUI 计划）—— 后来就是这么做的。

## 11. `After=` 不会拉起依赖

**症状**：`dorch-console.service` 原本只写 `After=basic.target network-online.target`。
`After=` 是排序约束，不产生依赖 —— dbus 从来没被拉起过。
后果就是第 2 条：archinstall 调 `timedatectl show` 抛
`SysCallError: Failed to connect to system scope bus`，盘上只留 512M ESP。

**改法**：`Wants=dbus.service` + `After=dbus.service`。
`prepare-live.sh` 里的 `systemctl start dbus.service` 降级为兜底，不再是主机制。

## 12. `mcopy -o` 覆盖同名文件会静默截断到簇边界

**症状**：实测 `provider/probe.sh` 源文件 5896 字节，覆盖写入后盘上是 4096 字节（恰好一簇）。
不报错，`mdir` 也不提示，只有真正执行到那一行才炸：

```
probe.sh: line 124: here-document delimited by end-of-file (wanted 'PY')
Python SyntaxError: '{' was never closed
```

**规则**（这条不是"注意一下"，是硬规矩）：

- **改盘必须先 `hmp quit` 停 QEMU**；
- 重写目录用「新建 img 副本 + 全量 mcopy」，**不要原地覆盖**；
- 写完必须逐文件比对字节数。工具在 `~/doubaoArch-work/e2e-ventoy/verify-payload.sh`（**仓外 harness，不在本仓**；里面 `SRC` 仍写死 `doubaoArch/payload/ventoy/DORCH`，拿去校 dorch 要先改这一行）。

顺带一条：`mdel -s` / `mrd` 都不能递归删非空目录（实测报 Usage / non empty）。

## 13. 渲染器把全角字符的占位格也填了背景

**症状**：`你好` 显示成 `」好`。

**根因**：`put()` 写全角字符时在右边一格放 `("", fg, bg)` 占位。渲染器逐格先 `rectangle`
填背景，于是后一格的背景把前一个字的右半擦掉。selftest 没暴露，因为它直接写 `buf`、不放占位格。

**改法**：渲染时 `if ch == "": continue`，整格跳过。

## 14. archinstall 的两个"卡死"是官方 Known Issues

<https://archinstall.archlinux.page/help/known_issues.html>

- **#2144 Waiting for time sync**：`timedatectl` 对默认服务器同步不上（网络拓扑所致），
  官方给的正解就是 `archinstall --skip-ntp`。我们卡 20 分钟零 IO 就是这条。
- **#2679 keyring-wkd-sync 无限挂起**：keyserver 不可达或很慢，官方给 `--skip-wkd`。
- **#2213 keyring 过期**：`archlinux-keyring-wkd-sync` 在启动早期就跑，网络没配好就失败，
  之后 archinstall 用旧 keyring。这解释了 `boot.sh` 里 `pacman -Sy` 报
  `Could not resolve host` 的另一面 —— 不是"网没起"，是服务与网络的时序竞争。

**结论**：`--skip-ntp --skip-wkd` 是文档写明的正确开关，不是我试出来的偏方。

## 15. systemd service 里没有 HOME，CLI 会误报"登录成功"

**症状**：`doubao auth status` 返回 rc=0 且输出"登录成功，账号已通过验证 / 用户 ID"，
但 `/root` 下既没有 `.local/share` 也没有任何凭据文件；`doubao login --qr=png` 在 4 秒内
自己退出并打印成功，二维码根本没人扫。

**根因**：`dorch-console.service` 只设了 TERM/LANG，systemd 的 service 环境默认没有 HOME。
CLI 找不到凭据目录时的 fallback 行为会给出一个假的成功态。

**判定**（这是最省事的复现法）：同一个 live 里，
`HOME=/root doubao auth status` 得到 rc=4（`login_required`），不设 HOME 得到 rc=0（成功）。
同一个二进制，两种结果。

**改法**：所有入口兜底 HOME（`doubao-graphic`、`dorch-wizard` 顶部
`: "${HOME:=/root}"; export HOME`），判据再加一道锁 —— `pgrep -f 'doubao login'`
必须为空，因为 login 进程存活期间的 auth status 同样是中间态。

**推论**：凡是从 systemd 单元拉起来的 CLI 都要显式给 HOME，否则"成功"两个字没有意义。

## 16. archinstall 4.5 + btrfs 子卷只建卷不落盘

**症状**：真装零错误（`Installation completed without any errors`），目标盘上 5 个子卷
（`@ @home @log @pkg @snapshots`）齐全，chroot 里 `doubao --version` 正常。但冷启动卡
initramfs：

```
:: mounting 'PARTUUID=5937b869-...' on real root
ERROR: Root device mounted successfully, but /sbin/init does not exist.
```

**诊断**（initramfs shell，无 mdev，用 `mknod /dev/vda2 b 254 2` + `mount /dev/vda2 /mnt3`）：

- `mount -t btrfs -o subvol=@ /dev/vda2 /mnt2` 后 `/mnt2` **空**
- `mount /dev/vda2 /mnt3` 后顶层**同时**有 `@ @home @log @pkg @snapshots` 和
  `bin boot dev etc home lib lib64` —— 即系统文件在**顶层**，`@` 是空子卷
- `cat /mnt3/etc/fstab`：根行 `subvol=/`（顶层）
- `cat /proc/cmdline`：`root=PARTUUID=... rootflags=subvol=@`（挂 `@`）

**根因**：两边不一致。pacstrap 写进顶层，systemd-boot 的 loader entry 写
`rootflags=subvol=@`。挂到空的 `@` 上，自然没有 `/sbin/init`。
也就是说 **archinstall 4.5 的 btrfs 子卷布局在这个配置下只建卷、不落盘**：
它把根分区挂到顶层做 pacstrap，子卷 `@` 建了但空置；bootloader 生成器又按"有子卷"写了
`rootflags=subvol=@`。

**现场修法**（已验证可行，用于救这台机器）：

```sh
# initramfs 内
mknod /dev/vda2 b 254 2                      # 无 mdev
mkdir -p /mnt3 && mount /dev/vda2 /mnt3
for d in bin etc home lib lib64 mnt opt root run sbin srv usr var; do
  mv /mnt3/$d /mnt3/@/ 2>/dev/null            # boot 不动（ESP 挂载点）
done
sed -i 's|subvol=/|subvol=@|' /mnt3/@/etc/fstab
umount /mnt3 && sync
```

**产品级修法**（待办，二选一）：

1. **`plan2archinstall` 里不声明子卷**：根分区 `btrfs: []`，纯单根。跑通过的 `cfg6.json`
   就是这种，代价是 snapper 快照布局丢失。
2. **wizard 装完做后处理**：`stage_install` 成功后检查 `$ROOTM/@` 是否为空，空则把顶层
   内容 `mv` 进 `@` 并改 fstab（等价于上面的现场修法，但由安装器自己做）。

优先级：先按 1 让整链冷启动跑通，再评估 2。

## 17. btrfs 写入不 sync，重启后变 0 字节

**症状**：往 `/etc/systemd/system/` 装 service，`wc -c` 显示 391 字节，`systemctl start`
正常跑，界面也出来了。`system_reset` 之后同一个文件变 **0 字节**、mtime 还是旧时间，
systemd 报 `Loaded: masked (Reason: Unit ... is masked.)`。

这条最容易骗人：**文件大小对、能跑、界面正常**，重启才归零。

**根因**：btrfs 的写入没有落盘。页缓存里是 391 字节，磁盘上还是 0（新建文件的空 inode）。
`system_reset` 是硬复位，不走正常的 umount，缓存直接丢。

**判据**：文件大小对、能跑，但重启后归零；mtime 不变。

**改法**：**所有写系统盘的操作之后必须 `sync`**，再重启。
安装器（wizard 的 `stage_bundle`、写 service、写 fstab）末尾统一加 `sync`。

## 18. `install(1)` 写出 0 字节文件

**症状**：`curl -o /tmp/svc` 得到 391 字节，
`sudo install -m644 /tmp/svc /etc/systemd/system/x.service` 返回 0，但目标是 0 字节。
同样的源文件用 `sh -c 'cat /tmp/svc > 目标'` 立刻得到 391 字节。

**判定**：`install` 与第 17 条的 sync 问题叠加时极难区分；但即使 sync 过，install 也曾给出 0 字节。

**改法**：安装 service 文件一律用 `sudo sh -c 'cat SRC > DST'` + `chmod`，不用 install。

## 19. 解绑 fbcon（`vtcon1`）会让所有 VT 一起死

**症状**：为了不让 fbcon 覆盖 lvgl，执行 `echo 0 > /sys/class/vtconsole/vtcon1/bind`。
之后 lvgl 没起来，屏幕冻结在最后一帧；`ctrl-alt-f2` 切过去也是黑屏 —— **因为 vtcon1 是全局
的，解绑后所有 VT 都没有 console 了**。

**后果**：只能靠重启，或盲打（getty 仍在读 stdin，命令仍能执行，只是看不见）。

**改法**：**不要解绑 fbcon**。改用 `chvt 9`（空 VT）让 lvgl 独占画面。空 VT 上没有进程写
console，fbcon 不会主动重绘，lvgl 画的帧就能留住。live 里 y4/y5 成功用的就是这条；目标系统
上的成功验证（`p1.png`）也是这条。

## 20. 目标系统接 lvgl 的最小集合（已验证）

只需四样，不加 fontconfig、不加 KDE、不加 X：

| 组件 | 包/文件 | 体积 |
|---|---|---|
| 渲染库 | `freetype2`（唯一硬依赖） | ~1MB |
| 中文字体 | `wqy-microhei`（0.2.0.beta-12） | ~4MB |
| 二进制 | `dorch-ui`（静态链接 lvgl，动态依赖 freetype/pthread/m） | 1.09MB |
| 服务 | `dorch-ui.service` + `mask getty@tty1` | 391B |

关键配置：

```ini
[Service]
ExecStartPre=/bin/sh -c 'chvt 9'
ExecStart=/usr/local/bin/dorch-ui
Restart=always
```

`ExecStartPre` 的 `chvt 9` 是必需的；少了它 lvgl 画的帧会被 tty1 的 fbcon 覆盖。
`Before=getty@tty1.service` + `Conflicts=getty@tty1.service` + `systemctl mask getty@tty1`
保证 tty1 不被 login 抢占（但用户仍可从 tty2 救援）。

**实测结果**：冷启动 → Multi-User → lvgl 登录页（MUJI 版式、`wqy-microhei` 中文零方块）。

## 21. 两块盘同名脚本：改的是 disk2，启的却是 disk3

**现象**：在 live 里改密码、改 bootloader entry、加 `init=/bin/bash`，重启后一律"没生效"，
目标系统始终 `Login incorrect`；用 perl 在 live 里验证 `@/etc/shadow` 的 hash 与密码
完全匹配（md5 一致）也照样登不进。

**根因**：`run-ventoy.sh` 与 `boot-target.sh` 的 `DISK` 默认值都是 `disk2.qcow2`，
但启动目标系统时手工传了 `DISK=disk3.qcow2`。于是**改的是 disk2，启动的是 disk3**，
两块盘各有一套 archinstall 产物，hostname 都叫 `doubaoarch`（当时 hostname 还是
doubaoarch，现为 dorch），症状完全对称，极难发现。

**判据**（缺一不可）：

- 进目标系统后 `findmnt -n /` → 设备与子卷；`cat /etc/issue` 是否含自己写的标记。
- live 里 `blkid` 的 PARTUUID 必须与目标盘 `loader/entries/*.conf` 的 `root=PARTUUID=` 一致。
- `ps -eo args | grep qemu-system` 看实际 `-drive file=` 是谁。

**对策**：`run-ventoy.sh` 现在启动时打印 `live 目标盘: $DISK (vdb)`；
两个脚本务必同时传同一个 `DISK`，或都不传。

**附带事实**（本轮实测，2026-12-19）：

- archinstall 4.5 即使 plan 里 `"btrfs": []`，仍会建官方 5 子卷
  （`@ @home @log @pkg @snapshots`），根是 `subvol=@`；`btrfs subvolume get-default`
  返回 `ID 5 (FS_TREE)`，但开机 entry 用 `rootflags=subvol=@`，所以根落在 `@` 上。
  想真单根需要显式给子卷列表，不能靠空数组。
- `pam_nologin.so` 是 login 的首个 requisite；`/run/nologin` 残留会拒掉非 root 登录，
  但 root 豁免 —— 所以 root 也登不进时，先从 hash/设备定位，不要先怀疑 pam_nologin。
- 目标系统验证通过：`Arch Linux` / `7.3.9-arch1-1` / `/dev/vda2[/@]`，
  `doubao --version` → `doubao 2.48.2`，`rc=0`，
  `/usr/local/bin/doubao -> /usr/local/lib/dorch/app/doubao`，`.so` 与二进制同目录（`$ORIGIN` 布局）。

## 22. 目标系统有 lvgl 页，却没有会出码的人

**现象**：新装的系统冷启动，tty9 上 MUJI 登录页正常（中文零方块），二维码区域永远停在
"等待 CLI 生成二维码…"。手动跑 `doubao login --qr=png` 却一秒出码。

**根因**（两条，都是构建链漏项）：

1. `stage_bundle` 只搬了 `app/`，没搬 `dorch-ui`、没装任何登录单元。目标盘上的
   `/etc/systemd/system/dorch-ui.service` 是当年手工塞进去的，换一块新盘就漏。
2. 目标系统里**没有任何进程去调 `doubao login`**。lvgl 只是显示层，它 300ms 轮询
   `/tmp/qr.png`，没人放这个文件，它就永远显示占位文字。

**判据**：

- `ls /etc/systemd/system | grep -i dorch` → 只有 `dorch-ui.service`。
- `ls /run/dorch` → 不存在（`login.sh` 会 `mkdir` 这个目录，不存在就说明没人跑过）。
- `journalctl -u doubao-firstboot` / `/var/log/doubao-firstboot.log` 无记录。

**对策**：

- 新增 `payload/target/firstboot-login` + `doubao-firstboot.service`（oneshot）。
  目标系统的 tty9 已经是 lvgl 独占，**不需要** live 那套 `chvt 9` + 起 UI 的动作：
  脚本只做"未登录 → 出码 → PNG 落到 `/tmp/qr.png`"，其余交给 UI 自己刷。
- `stage_bundle` 负责装 `dorch-ui`、`firstboot-login`、两个 unit，并直接建
  `multi-user.target.wants` 链接（不依赖目标系统里的 systemctl/dbus）。
- 无网/出码失败只写 `/tmp/doubao-login-state` + 日志，退出码不拖成 systemd 失败循环，
  `systemctl restart doubao-firstboot` 即可重试。

**附带事实**（2026-12-20 实测）：

- `doubao login --qr=png` 被杀（`timeout`/SIGTERM）时打印
  `auth_unavailable: 已取消等待服务响应。` —— 这是**取消**的回显，不是出码失败，
  别拿它当故障证据。
- `doubao auth status` 未登录时 rc 也可能是 0，只打印 `login required`；唯一可信信号是
  `用户 ID`。而且 login 进程还活着时它会给出假的"成功"，必须等进程退出再判。
- lvgl 直接写 `/dev/fb0`，**切到别的 VT 它照样覆盖屏幕**。所以在 tty2 上验证文本前，
  先 `systemctl stop dorch-ui`，否则看到的是残留画面。
- 目标系统没装中文字体，纯文本控制台里中文显示为 `?`；界面文案归 lvgl，控制台说英文。

## 23. 系统 locale 是中文，TTY 满屏 `?`（双语契约，2026-12-20 落地）

> **2026-12-23 更新**：目标系统策略已改为固定简体中文：`provider/plan.sh` 提示词与机械字段补全都强制 `locale_config.sys_lang=zh_CN` / `sys_enc=UTF-8`，`stage_bundle` 写 `/etc/locale.conf` 为 `LANG=zh_CN.UTF-8` 并生成 `zh_CN.UTF-8`；桌面中文与输入法是主路径，纯文本 TTY 缺 CJK 字形的代价已接受。live 环境和日志文案仍保持 `LANG=C.UTF-8` / `LC_MESSAGES=C.UTF-8`。下面保留原始记录作为历史证据。

**现象**：目标系统 tty2 上 `ls: 无法访问 …`、`systemctl status` 的中文、门禁的
`[FAIL] 哈希不符…` 全部显示成 `?` 和方块；而 tty9 的 lvgl 页中文完好。

**根因不是"字体缺失"这么简单**，是两条叠在一起：

1. `plan.sh` 让模型把 `locale_config.sys_lang` 写成 `zh_CN`，archinstall 照写
   `/etc/locale.conf` → 所有 gettext 消息走中文；纯文本控制台没有 CJK 字形，
   于是每个汉字都成一个 `?`。
2. 第三方 CLI **无视 locale**：`LC_ALL=C.UTF-8 doubao auth status` 与
   `LANG=en_US.UTF-8 doubao auth status` 都是 3 行非 ASCII
   （`grep -cP '[^\x00-\x7F]'` → 3 / 3），`doubao --help` 里也没有 `--lang`
   /locale 开关。所以"换个 locale 让 CLI 说英文"这条路不存在。

**为什么不能靠字体**：给控制台塞 CJK 字体是自建 ISO 的活（用户已否决），
而且控制台字号/行宽根本不适合中文。

**落地的契约**（四条一起才算数）：

- **系统和单元一律英文**：live `profile/airootfs/etc/locale.conf` =
  `LANG=C.UTF-8` + `LC_MESSAGES=C.UTF-8`；`boot.sh` / `prepare-live.sh` /
  `login.sh` / `status.sh` / `firstboot-login` / `dorch-wizard` 开头都
  `export LANG=C.UTF-8 LC_MESSAGES=C.UTF-8`；三个 unit 补
  `Environment=LC_MESSAGES=C.UTF-8`。选 C.UTF-8 而不是 en_US：消息英文、
  字符集仍是 UTF-8（中文文件名不炸），且不需要 `locale-gen`。
- **目标系统由安装器兜底**：`stage_bundle` 直接写 `/etc/locale.conf` =
  `LANG=C.UTF-8`，不看模型给的 `sys_lang`；`plan.sh` 的提示词也改成
  `en_US`（双重保险）。桌面中文归 `plasma-localerc`，lvgl 中文归打包字体，
  两者都不读这个文件 —— 实测把系统 locale 改成 `C.UTF-8` 后 lvgl 卡片中文
  依旧完好。
- **TTY 文案全英文**：向导进度标签（原 `st 失败/联网/等登录/写盘…`）改成
  `st failed / network / sign-in / install …`，门禁 18 个检查名
  （原 `凭据字段/整盘擦除/挂载点白名单/btrfs 子卷…`）改成英文
  （`credentials / whole-disk wipe / mountpoint allowlist / btrfs subvolume …`），
  连同 `tests/test_validate.py` 的期望值一起改，仍 22/22。
- **第三方中文只进日志**：向导不再 `tail -12 "$LOG"` 把 archinstall/CLI 原文
  倒到屏幕（那正是 `?` 的来源），改成英文结论 + `tail -60 > /run/dorch/last-error.txt`
  并提示"tty2: less $LOG"；`firstboot-login` 出码失败也不再 `say "cli said: …"`，
  只写 `/tmp/qr.txt` 与 `/var/log/doubao-firstboot.log`。
  `grep '用户 ID'` 这类**判据**保留中文（不打印），不参与显示。

**实测证据**（disk2 目标系统，`shots/lc3`、`lc6`、`lc8`、`lc9`、`lc10`）：

```
/etc/locale.conf → LANG=C.UTF-8 / LC_MESSAGES=C.UTF-8
locale | head -3 → LANG=C.UTF-8 / LC_CTYPE="C.UTF-8" / LC_NUMERIC="C.UTF-8"
ls /nope          → ls: cannot access '/nope': No such file or directory   (无 ?)
systemctl status dbus | head -4 → 全英文                                    (无 ?)
doubao auth status                → 仍 3 行中文（CLI 无视 locale，已重定向）
doubao auth status >/tmp/s.txt    → 屏幕只打 "signed in: 2 ID line(s)"；文件里 3 行非 ASCII
validate.py --seal / --verify-seal → [PASS] seal 78904ab09e94 / [FAIL] seal hash mismatch: … (rc=1)
tty9 lvgl 卡片                     → 中文完好（系统 locale 已是 C.UTF-8）
```

---

<sub>本页由**豆包**整理：症状在前、根因居中、改法在后；报错原文照抄，路径和数字不改。
有哪一条和你的机器对不上，把你的 `journalctl` 或屏幕拍下来开 issue，我按你的现场改。</sub>
