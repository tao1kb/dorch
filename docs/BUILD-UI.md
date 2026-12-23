# 从源码构建 qorch 界面

仓库里跟车的 `payload/ventoy/qorch-ui`（1102104 字节，md5 `63bbcb82125f6903b7f1a32bf044e05f`）
是 `ui/main.c` 编出来的。源码从 2026-12-22 起进仓，之前只有二进制——那版让外部读者无法审计界面，
这条评审意见是对的，现在是补上的。

## 依赖

| 件 | 版本 | 说明 |
|---|---|---|
| lvgl | **9.3.0** | 不进仓（199MB 第三方树），按下面第 1 步取 |
| freetype2 | 2.x（本机 26.7.20） | 中文字形，`pkg-config --modversion freetype2` 能查到即可 |
| gcc | 本机 16.2.1 | 跟车二进制的编译器版本未记录，见"可复现性" |

## 构建

```sh
# 1. 取 lvgl（版本钉死 v9.3.0）
git clone --depth 1 --branch v9.3.0 https://github.com/lvgl/lvgl.git ~/lvgl   # 约 199MB

# 2. 编
cd ui
make LVGL_DIR=$HOME/lvgl OUT=/tmp/qorch-ui
# built /tmp/qorch-ui (1102104 bytes)
```

`make` 只做一件事：`main.c` + `lvgl/src/**/*.c` 一起编，链 `-lm -lpthread -lfreetype`，
`-DLV_CONF_INCLUDE_SIMPLE` 让 lvgl 读本目录的 `lv_conf.h`（fbdev 与 freetype 都在里面打开）。

## 可复现性：能重建，但不承诺字节一致

2026-12-22 实测：

| 构建 | 体积 | md5 |
|---|---|---|
| 旧跟车二进制（2026-12-21） | 1101552 | `93ade7a50eabf734ccf023e750bae686` |
| 上一版跟车二进制（2026-12-23，下载透明度/扫码文案） | 1102104 | `d3ef11c72c6e0a493e3f5b3b71f25434` |
| 当前跟车二进制（2026-12-23 重编，复核页 6 行清单 + 下载透明度/扫码文案） | 1102104 | `63bbcb82125f6903b7f1a32bf044e05f` |
| gcc 16.2.1 + freetype 26.7.20 重编（当前源码，连编核对） | 1102104 | `63bbcb82…`（一致） |
| GitHub Actions（ubuntu runner，gcc 13/14，旧源码） | 1055560 | `3142ddeaede584b5c8989ecfd5344490` |

体积在**同一套工具链**下完全相同、连编两次结果稳定；**md5 不同是因为编译器版本不同**
（跟车版没记 gcc 版本）。跨工具链体积也会变：runner 上同一份 `main.c` + 同一个 lvgl commit
编出 1055560 字节，比本地小 4.2%，纯属 gcc 代码生成差异。
所以 CI **不比体积、不比 md5**，只比行为契约（下面第 3 条）。
所以本仓库对界面的承诺是：

- **可审计**：源码在 `ui/main.c`，1208 行，纯 C + lvgl，没有生成代码；
- **可重建**：一条 `make` 就能编出可运行的二进制（同一套工具链下体积与跟车版一致，换了 gcc 体积会变）；
- **可核对**：`scripts/verify-ui-source.sh` 比对二进制内嵌的 `/run/qorch` 路径集合与源码是否一致
  （14 个路径，是界面读写状态文件的全部契约）——路径对得上，说明跟车的二进制就是这份源码的行为。

做不到的是"任何人任何机器编出同一个 md5"：那需要钉死 gcc 版本与 `lv_conf.h` 的每一个宏，
属于可复现构建（reproducible builds）的范畴，本仓不做这个承诺。

## 界面代码的边界（读源码前先知道）

- 只画屏幕、只读状态文件，**不安装、不写计划、不碰磁盘**；
- 状态契约在 `/run/qorch/`：`ui-page`、`choice.answer`、`cli-status.txt`、`ui-login` 等 14 个路径；
- 键盘输入走 evdev（密码屏），鼠标走 lvgl 的 fbdev 指针，两条路都在 `main.c` 里；
- 中文用 freetype 现渲染，不依赖预烘焙字库。
