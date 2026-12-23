// qorch · lvgl 显示层（Quanya / 全雅 VI，见 docs/brand.md）
//
// 这个进程独占屏幕。qwen-code 只在后台当引擎：它的 stdout/stderr 全部进日志，
// 二维码由它生成 PNG、这里读进来画 —— 屏幕上不出现任何终端文字。
#include "lvgl.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <fcntl.h>
#include <sys/stat.h>
#include <termios.h>
#include <pthread.h>
#include <errno.h>
#include <linux/input.h>

/* 色板：Quanya（全雅）令牌，与 quanya-tokens.css 一一对应。
   中性照抄；红只做印（编号/失败/页码），合计不超过两成面积里的一小块。
   屏幕适配：规范里的 0.4pt 细线 #ECECEE 在 1px 屏上几乎不可见，线与轨道加深一档到 #DCDCDE；
   卡片描边用弱化档 #9A9A9E，让卡片立起来但不做阴影。 */
#define C_PAPER  0xFFFFFF   /* paper  纸：页面底 */
#define C_CARD   0xF7F7F8   /* bg     浅底：卡片/选中/输入框底、比例条 */
#define C_INK    0x2B2B2C   /* ink    墨：主文字 */
#define C_INK2   0x5A5A5C   /* ink2   次墨：正文 */
#define C_MUTE   0x9A9A9E   /* muted  弱化：辅助、占位、卡片描边 */
#define C_RULE   0xDCDCDE   /* line   细线（屏幕适配档） */
#define C_LINE   0x9A9A9E   /* muted  卡片描边 */
#define C_RED    0xA82C22   /* red    正红：只做印（编号、失败） */
#define C_RED_D  0x6E1A14   /* red-d  深红：落款/黑底页正文 */
#define C_RED_T  0xF7EFEC   /* red-t  米红底：高亮条专用 */

#define FONT_CN "/usr/local/share/fonts/qorch/wqy-microhei.ttc"  /* 文泉驿微米黑：5MB，live 最小体积中文 */
#define FONT_NUM "/usr/share/fonts/inter/Inter.ttc"                  /* Inter：数字、眉批、页码 */
#define QR_PNG  "/tmp/qr.png"
#define QR_BOX  300   /* 卡片里二维码的方框边长 */
#define QR_TOP  20    /* 方框距卡片上沿 */
#define PAGE_FILE "/run/qorch/ui-page"
#define ANSWER_FILE "/run/qorch/choice.answer"
#define UIDIR       "/run/qorch"
#define UI_TITLE    UIDIR "/ui-title"
#define UI_SUB      UIDIR "/ui-sub"
#define UI_STEP     UIDIR "/ui-step"
#define UI_OPTS     UIDIR "/ui-opts"
#define UI_PCT      UIDIR "/ui-pct"
#define UI_LINE     UIDIR "/ui-line"
#define UI_TEXT     UIDIR "/ui-answer"
#define UI_STREAM   UIDIR "/ui-stream"
#define UI_CHECK    UIDIR "/ui-check"
#define UI_GEN      UIDIR "/ui-gen"     /* ui_pass 每次重新提问都换一个代号，强制重画清空输入框 */
#define CLI_FILE    "/run/qorch/cli-status.txt"   /* 第一行百分比，第二行当前动作 */

static lv_obj_t * scr;
static lv_group_t * grp;
static uint32_t page_born;          /* 这一页什么时候建的 */
static lv_indev_t * ptr_indev;      /* 鼠标/平板：用来判断用户真的动了手 */
static uint32_t motion_tick;        /* 指针最后一次移动的时刻 */
static lv_obj_t * hb_lab;           /* 状态栏右侧那颗心跳 */
static uint32_t hb_beat;            /* 心跳计数：数字在涨就是活的 */
static lv_obj_t * sel_hint;         /* 列表页底部那行回执 */
static lv_font_t *f_h1, *f_h2, *f_body, *f_small, *f_lab, *f_wm, *f_num;

static int SW, SH, M;

/* 备用输入：直接读 UI 独占的那个 VT。evdev 那一路在某些机器/虚拟机上接不上，
   这时键盘照样能操作。1=上 2=下 3=确认。 */
static volatile int g_key;
static uint32_t page_born_ms;   /* 换页时刻：换页瞬间残留的按键一律不认 */

/* ---------------------------------------------------------------- 基础件 */
static void flat(lv_obj_t * o, lv_color_t bg)
{
    lv_obj_set_style_bg_color(o, bg, 0);
    lv_obj_set_style_bg_opa(o, LV_OPA_COVER, 0);
    lv_obj_set_style_border_width(o, 0, 0);
    lv_obj_set_style_radius(o, 0, 0);
    lv_obj_set_style_shadow_width(o, 0, 0);
    lv_obj_remove_flag(o, LV_OBJ_FLAG_SCROLLABLE);
}

static lv_obj_t * label(lv_obj_t * parent, const char * txt, lv_font_t * f,
                        uint32_t color, int x, int y)
{
    lv_obj_t * l = lv_label_create(parent);
    lv_label_set_text(l, txt);
    lv_obj_set_style_text_font(l, f, 0);
    lv_obj_set_style_text_color(l, lv_color_hex(color), 0);
    lv_obj_set_pos(l, x, y);
    return l;
}

/* 拉丁小标签：全大写 + 字距，VI 里的 Label/Tag 档 */
static lv_obj_t * label_ls(lv_obj_t * parent, const char * txt, lv_font_t * f,
                           uint32_t color, int x, int y, int ls)
{
    lv_obj_t * l = label(parent, txt, f, color, x, y);
    lv_obj_set_style_text_letter_space(l, ls, 0);
    return l;
}

static lv_obj_t * label_r(lv_obj_t * parent, const char * txt, lv_font_t * f,
                          uint32_t color, int right_gap, int y)
{
    lv_obj_t * l = label(parent, txt, f, color, 0, y);
    lv_obj_align(l, LV_ALIGN_TOP_RIGHT, -right_gap, y);
    return l;
}

static lv_obj_t * label_w(lv_obj_t * parent, const char * txt, lv_font_t * f,
                          uint32_t color, int x, int y, int w)
{
    lv_obj_t * l = label(parent, txt, f, color, x, y);
    lv_obj_set_width(l, w);
    lv_label_set_long_mode(l, LV_LABEL_LONG_WRAP);
    return l;
}

static void rule(lv_obj_t * parent, int x, int y, int w)
{
    lv_obj_t * r = lv_obj_create(parent);
    flat(r, lv_color_hex(C_RULE));
    lv_obj_set_size(r, w, 1);
    lv_obj_set_pos(r, x, y);
}

static void header(const char * step)
{
    /* Quanya：3mm 红方块做印，字标左对齐，红只占 <=2% 版面 */
    lv_obj_t * seal = lv_obj_create(scr);
    flat(seal, lv_color_hex(C_RED));
    lv_obj_set_size(seal, 12, 12);
    lv_obj_set_pos(seal, M, 62);
    label_ls(scr, "QORCH", f_wm, C_INK, M + 24, 58, 4);
    if (step && step[0]) {
        /* 页码属「印」：印红，不是弱化灰 */
        lv_obj_t * st = label_ls(scr, step, f_num, C_RED, 0, 62, 1);
        lv_obj_align(st, LV_ALIGN_TOP_RIGHT, -M, 62);
    }
    rule(scr, M, 100, SW - 2 * M);
    /* 0.6pt 红头线：压在灰细线左端，Width 48px，Quanya 的三条硬规则之一 */
    lv_obj_t * rl = lv_obj_create(scr);
    flat(rl, lv_color_hex(C_RED));
    lv_obj_set_size(rl, 48, 2);
    lv_obj_set_pos(rl, M, 99);
}

/* ---------------------------------------------------------------- 状态栏 */
/* 全程贴底：CPU / 内存 / 网络 / 开机时长。
   lvgl 独占 tty9，用户在屏幕上根本看不到 tty1 那行遥测，所以这行必须自己带，
   而且不能只在某一页有——换页时 footer() 会重建，指针跟着换。 */
static lv_obj_t * sb_stat;
/* tty9 兜底输入只在 evdev 键盘缺席时才开：tty9 是活动 VT，内核 printk 的
   每一行都以 \n 结尾，被这条通路当成 Enter 吃掉，表现就是"用户没按，选择自己确认了"。 */
/* 这条保底输入永久关闭：tty9 是活动 VT，内核 printk 每行以 \n 结尾，
   被读成 Enter，于是选盘/密码/复核全被自动确认。evdev 已实测可用
   （三条 kbd handler 全挂 indev，方向键 code=18、Enter code=10）。 */
static int tty_fallback = 0;

static int cpu_pct(void)
{
    static long long last_idle = 0, last_all = 0;
    static int last = -1;
    FILE * f = fopen("/proc/stat", "r");
    if (!f) return last;
    char line[256];
    if (!fgets(line, sizeof line, f)) { fclose(f); return last; }
    fclose(f);
    long long v[8] = {0};
    int n = sscanf(line, "cpu %lld %lld %lld %lld %lld %lld %lld %lld",
                   &v[0], &v[1], &v[2], &v[3], &v[4], &v[5], &v[6], &v[7]);
    if (n < 4) return last;
    long long all = 0;
    for (int i = 0; i < (n < 8 ? n : 8); i++) all += v[i];
    long long idle = v[3] + (n > 4 ? v[4] : 0);
    if (last_all && all > last_all) {
        long long da = all - last_all, di = idle - last_idle;
        last = (int)(100 - (di * 100 / da));
        if (last < 0) last = 0;
        if (last > 99) last = 99;
    }
    last_all = all; last_idle = idle;
    return last;
}

static int mem_pct(void)
{
    FILE * f = fopen("/proc/meminfo", "r");
    if (!f) return -1;
    long long total = 0, avail = 0;
    char k[64]; long long v;
    while (fscanf(f, "%63s %lld %*s", k, &v) == 2) {
        if (strcmp(k, "MemTotal:") == 0) total = v;
        else if (strcmp(k, "MemAvailable:") == 0) avail = v;
        if (total && avail) break;
    }
    fclose(f);
    if (!total) return -1;
    return (int)((total - avail) * 100 / total);
}

static int net_up(void)
{
    FILE * f = fopen("/proc/net/dev", "r");
    if (!f) return 0;
    char line[256]; int up = 0;
    while (fgets(line, sizeof line, f)) {
        char * c = strchr(line, ':');
        if (!c) continue;
        *c = 0;
        char * name = line;
        while (*name == ' ') name++;
        if (strcmp(name, "lo") == 0) continue;
        char p[96];
        snprintf(p, sizeof p, "/sys/class/net/%s/operstate", name);
        FILE * o = fopen(p, "r");
        if (!o) continue;
        char st[16] = "";
        if (fgets(st, sizeof st, o) && strncmp(st, "up", 2) == 0) up = 1;
        fclose(o);
    }
    fclose(f);
    return up;
}

static void update_status(void)
{
    if (!sb_stat) return;
    int c = cpu_pct(), m = mem_pct();
    double up = 0;
    FILE * f = fopen("/proc/uptime", "r");
    if (f) { if (fscanf(f, "%lf", &up) != 1) up = 0; fclose(f); }
    int h = (int)(up / 3600), mi = (int)((up - h * 3600) / 60), se = (int)up % 60;
    lv_label_set_text_fmt(sb_stat, "CPU %s%d%%    MEM %s%d%%    NET %s    UP %02d:%02d:%02d",
                          c < 0 ? "-- " : "", c < 0 ? 0 : c,
                          m < 0 ? "-- " : "", m < 0 ? 0 : m,
                          net_up() ? "OK" : "--", h, mi, se);
}

static void footer(void)
{
    rule(scr, M, SH - 74, SW - 2 * M);
    sb_stat = label_ls(scr, "CPU --    MEM --    NET --    UP 00:00:00",
                       f_num, C_MUTE, M, SH - 52, 1);
    /* 心跳：UI 主循环每 250ms 翻一次。画面冻住时这颗点也停——
       用户不需要别的办法就能判断"死没死"，这比 uptime 可靠（uptime 是内核的）。 */
    hb_lab = label_ls(scr, "○ 心跳 0", f_num, C_INK2, 0, SH - 50, 2);
    lv_obj_align(hb_lab, LV_ALIGN_TOP_RIGHT, -M, SH - 50);
    update_status();
}

/* ---------------------------------------------------------------- 登录页 */
static void load_page_text(void);
static char pg_title[160], pg_sub[320], pg_step[40];

static void page_login(void)
{
    sel_hint = NULL;   /* 上一页的底部提示已经随 clean 消失 */
    lv_obj_clean(scr);
    load_page_text();
    header(pg_step[0] ? pg_step : "");

    int y = 150;
    /* 卡片几何先算：左侧长句要用卡片左边界来定换行宽度。 */
    int card_w = 420, card_h = 490;
    int cx = SW - M - card_w;
    int cy = 140;

    /* 对外文案只谈"您的 CLI 账号"，不把第三方品牌/产品名当主体。 */
    label(scr, "登录您的 CLI 账号", f_h1, C_INK, M, y);
    label(scr, "Sign in to your CLI account", f_small, C_MUTE, M, y + 52);

    static const char * cn[3] = {
        "这张码从哪来",
        "扫了会发生什么",
        "不想扫也没关系",
    };
    static const char * cn2[3] = {
        "二维码由本机 CLI 生成；用手机相机或浏览器扫这一屏都行。",
        "把这台机器登录进你的账号，手机上会先让你确认。",
        "二维码 5 分钟过期，过期会自动换新码，共试三轮。",
    };
    static const char * en[3] = {
        "Drawn by the CLI here; scan with your phone camera or browser.",
        "Signs THIS machine into your account. Phone confirms first.",
        "Code expires after 5 minutes; replaced automatically, up to 3 rounds.",
    };
    int by = y + 120;
    int cw = cx - (M + 34) - 16;
    if (cw < 120) cw = SW - 2 * M;
    for (int i = 0; i < 3; i++) {
        char num[4];
        snprintf(num, sizeof num, "0%d", i + 1);
        label(scr, num, f_small, C_RED, M, by + 2);
        label(scr, cn[i], f_body, C_INK, M + 34, by);
        label_w(scr, cn2[i], f_small, C_INK2, M + 34, by + 26, cw);
        label_w(scr, en[i], f_small, C_MUTE, M + 34, by + 46, cw);
        by += 96;
    }
    label_w(scr,
        "扫码前不会写入本机凭据；登录与模型请求由您自备的 CLI 直接与对应服务商"
        "通信，请遵守其条款。登录凭据只保存在本机，可随时删除配置目录退出。",
        f_small, C_MUTE, M, by + 6, cx - M - 20);

    /* 右侧：白卡 + 二维码 */
    lv_obj_t * card = lv_obj_create(scr);
    flat(card, lv_color_hex(C_CARD));
    lv_obj_set_size(card, card_w, card_h);
    lv_obj_set_pos(card, cx, cy);

    /* 登录状态由 login.sh 写 /run/qorch/ui-login：
       qr = 等扫码，ok = 已登录，fail = 没登上。
       以前只看 qr.png 在不在 —— 扫完 login.sh 把图删掉，界面立刻退回"等待生成
       二维码"，用户以为没扫上，屏幕来回闪。 */
    char lst[16] = "";
    FILE * lf = fopen("/run/qorch/ui-login", "r");
    if (lf) { if (!fgets(lst, sizeof lst, lf)) lst[0] = 0; fclose(lf); }
    lst[strcspn(lst, "\r\n")] = 0;   /* 文件里是 "ok\n"，不掐掉换行就永远不相等 */
    if (strcmp(lst, "ok") == 0) {
        label(card, "已登录", f_h2, C_INK, 40, QR_TOP + 40);
        label(card, "这台机器已经连上你的账号。", f_body, C_INK2, 40, QR_TOP + 92);
        label(card, "继续往下走，不用再扫码。", f_small, C_MUTE, 40, QR_TOP + 126);
    } else if (access(QR_PNG, R_OK) == 0) {
        lv_obj_t * qr = lv_image_create(card);
        lv_image_set_src(qr, "A:" QR_PNG);
        lv_obj_update_layout(scr);
        int iw = lv_obj_get_width(qr);
        fprintf(stderr, "[ui] qr src=%s w=%d\n",
                lv_image_get_src(qr) ? (const char *)lv_image_get_src(qr) : "(null)", iw);
        /* 图必须缩到固定方框里，而且**对象框**也要一起改小：
           只设 scale 时对象框还是原尺寸，lv 会把缩放后的图在框里居中，
           下方两行说明就会压在图上（u2 那张截图就是这个）。 */
        if (iw > 0 && iw > QR_BOX) {
            lv_image_set_scale(qr, (uint32_t)(256 * QR_BOX / iw));
            lv_obj_set_size(qr, QR_BOX, QR_BOX);
        }
        lv_obj_align(qr, LV_ALIGN_TOP_MID, 0, QR_TOP);
        fprintf(stderr, "[ui] qr box=%dx%d scale ok\n",
                lv_obj_get_width(qr), lv_obj_get_height(qr));
    } else {
        label(card, "等待 CLI 生成二维码…", f_body, C_MUTE, 30, QR_TOP + QR_BOX / 2 - 10);
    }

    /* 抬到卡内 86/58：原来贴着下沿，英文那行正好压在边界上。 */
    /* 说明文字锚在二维码方框下方，不再按卡片底边算 —— 图多大都不打架。 */
    label(card, "使用对应手机 App 扫码", f_body, C_INK, 32, QR_TOP + QR_BOX + 26);
    label(card, "scan with the app for that account", f_small, C_MUTE, 32,
          QR_TOP + QR_BOX + 52);
    /* 提到 App 就必须同屏撇清关系（合规第 5 条），小字、同页。 */
    label_w(scr,
        "第三方名称 / App 仅用于说明兼容性，本项目与相关公司无隶属、赞助或背书关系。",
        f_small, C_MUTE, cx, cy + card_h + 18, card_w);

    footer();
}

/* ---------------------------------------------------------------- 选择页 */
static void write_answer(int idx)
{
    fprintf(stderr, "[ui] WRITE answer=%d\n", idx + 1);
    char buf[8];
    snprintf(buf, sizeof buf, "%d", idx + 1);
    int fd = open(ANSWER_FILE, O_WRONLY | O_CREAT | O_TRUNC, 0644);
    if (fd >= 0) { ssize_t n = write(fd, buf, strlen(buf)); (void)n; close(fd); }
}

static void on_key(lv_event_t * e)
{
    int idx = (int)(intptr_t)lv_event_get_user_data(e);
    if (lv_event_get_key(e) == LV_KEY_ENTER) write_answer(idx);
}

/* ---------------------------------------------------------------- 通用交互页 */
/* 向导不再在 tty1 上问数字：它把这些文件写好，UI 画成一张卡，答案回传文件。
   title / sub / step 是文案，opts 每行一项，pct+line 是进度。 */
/* 日志行里全是 ANSI 转义（pacman 的进度条），直接塞进 label 就是一片乱码方块。
   只留可见字符，制表/回车一律当空格。 */
static void strip_ansi(const char * in, char * out, int n)
{
    int o = 0;
    for (int i = 0; in[i] && o < n - 1; i++) {
        unsigned char c = (unsigned char)in[i];
        if (c == 0x1b) {                    /* ESC ... 跳到终止符 */
            i++;
            if (in[i] == '[') { i++; while (in[i] && !(in[i] >= '@' && in[i] <= '~')) i++; }
            continue;
        }
        if (c < 0x20) { if (o && out[o - 1] != ' ') out[o++] = ' '; continue; }
        out[o++] = (char)c;
    }
    out[o] = 0;
}


static void read1(const char * path, char * buf, int n)
{
    buf[0] = 0;
    FILE * f = fopen(path, "r");
    if (!f) return;
    if (!fgets(buf, n, f)) buf[0] = 0;
    fclose(f);
    char * p = strpbrk(buf, "\r\n");
    if (p) *p = 0;
}

static void load_page_text(void)
{
    read1(UI_TITLE, pg_title, sizeof pg_title);
    read1(UI_SUB, pg_sub, sizeof pg_sub);
    read1(UI_STEP, pg_step, sizeof pg_step);
}

static void write_text(const char * path, const char * txt)
{
    int fd = open(path, O_WRONLY | O_CREAT | O_TRUNC, 0600);
    if (fd >= 0) {
        fchmod(fd, 0600);
        ssize_t n = write(fd, txt, strlen(txt));
        (void)n;
        close(fd);
    }
}

/* 焦点行：Quanya 的 0.6pt 红头线当左条，印红，不铺彩色块 */
static void on_row_focus(lv_event_t * e)
{
    lv_obj_t * o = (lv_obj_t *)lv_event_get_target(e);
    int on = (lv_event_get_code(e) == LV_EVENT_FOCUSED);
    lv_obj_set_style_border_side(o, on ? LV_BORDER_SIDE_LEFT : LV_BORDER_SIDE_NONE, 0);
    lv_obj_set_style_border_width(o, on ? 3 : 0, 0);
    lv_obj_set_style_border_color(o, lv_color_hex(C_RED), 0);
    /* 焦点落在哪一行，底部就报出来：点了没点上，一眼就知道 */
    if (on && sel_hint && lv_obj_is_valid(sel_hint)) {
        lv_obj_t * lab = lv_obj_get_child(o, 0);
        const char * t = lab ? lv_label_get_text(lab) : "";
        lv_label_set_text_fmt(sel_hint, "已选「%s」　·　按 Enter 确认", t);
        lv_obj_set_style_text_color(sel_hint, lv_color_hex(C_INK), 0);
    }
}

static void on_row_pick(lv_event_t * e)
{
    int idx = (int)(intptr_t)lv_event_get_user_data(e);
    fprintf(stderr, "[ui] row idx=%d code=%d key=%u\n", idx,
            (int)lv_event_get_code(e), (unsigned)lv_event_get_key(e));
    /* 点击可以确认，但必须"人手真的动过"：QEMU 的绝对坐标平板会在换页瞬间
       补发一次 CLICKED（日志里 code=10 就是它），它前面没有任何指针移动。
       那种点击不认——否则落在第一行等于替用户点了"开始"。 */
    /* 点击只选中，不确认：设备会在换页瞬间补发点击，无法和真点击区分，
       而"确认"是不可撤销的动作，不能交给一次来路不明的点击。 */
    if (lv_event_get_code(e) == LV_EVENT_CLICKED) {
        lv_group_focus_obj(lv_event_get_target(e));
        return;
    }
    if (lv_event_get_code(e) == LV_EVENT_KEY) {
        uint32_t k = lv_event_get_key(e);
        /* 刚建页 400ms 内的 Enter 不算：翻页瞬间可能带着上一个页面的按键残留
           （实测过一个卡住的回车，能把每一页都自动确认掉）。 */
        if (k == LV_KEY_ENTER && lv_tick_get() - page_born < 150) return;
        /* LVGL 只会为 NEXT/PREV 换焦点，方向键是发给聚焦对象的，得自己挪 */
        if (k == LV_KEY_DOWN) { lv_group_focus_next(grp); return; }
        if (k == LV_KEY_UP)   { lv_group_focus_prev(grp); return; }
        if (k != LV_KEY_ENTER) return;
    }
    if (sel_hint) {
        lv_obj_t * lab = lv_obj_get_child((lv_obj_t *)lv_event_get_target(e), 0);
        lv_label_set_text_fmt(sel_hint, "已确认「%s」，正在往下走…",
                             lab ? lv_label_get_text(lab) : "");
    }
    write_answer(idx);
}

#define MAX_OPT 8
static void page_list(void)
{
    load_page_text();
    sel_hint = NULL;   /* 上一页的底部提示已经随 clean 消失 */
    lv_obj_clean(scr);
    header(pg_step);

    /* 底部安全区：footer 分隔线在 SH-74，提示行贴其上方，选项区永远不许越过提示行。
       字号放大后必须按实际高度重排，不能沿用小字号时代的固定 y 累加。 */
    const int hint_y = SH - 74 - 34;
    if (pg_title[0]) label_w(scr, pg_title, f_h1, C_INK, M, 158, SW - 2 * M);
    /* 副标题必须给宽度并允许换行：按内容宽度铺会直接铺出屏幕右边，字被裁掉。 */
    lv_obj_t * sub = NULL;
    if (pg_sub[0]) sub = label_w(scr, pg_sub, f_body, C_INK2, M, 232, SW - 2 * M);

    char opts[MAX_OPT][160];
    int n = 0;
    FILE * f = fopen(UI_OPTS, "r");
    if (f) {
        while (n < MAX_OPT && fgets(opts[n], sizeof opts[n], f)) {
            char * p = strpbrk(opts[n], "\r\n");
            if (p) *p = 0;
            if (opts[n][0]) n++;
        }
        fclose(f);
    }

    /* 可选的"事前确认"清单：准备页把用户该知道的事写在选项上面，
       不塞进可选项里——选项是给用户按的，清单是给用户读的。 */
    /* 复核页最多 6 行：磁盘/分区/桌面/系统/软件包（2 行），每行由向导控制
       在单行宽度内；行数多时收紧行距，给下面两个按钮留出可读高度。 */
    char chk[6][256]; int nc = 0;
    {
        FILE * cf = fopen(UI_CHECK, "r");
        if (cf) {
            while (nc < 6 && fgets(chk[nc], sizeof chk[nc], cf)) {
                char * q = strpbrk(chk[nc], "\r\n");
                if (q) *q = 0;
                if (chk[nc][0]) nc++;
            }
            fclose(cf);
        }
    }
    page_born = lv_tick_get();
    /* 选项区起点跟副标题的真实高度走：副标题换行后不能压到清单和选项 */
    /* 副标题会换行，固定预留两行高度，不赌运行时测量；字号放大后按行高实算 */
    int lh = f_body->line_height > 0 ? f_body->line_height : 30;
    int y = 232 + (sub ? 2 * lh + 16 : 56);
    int chk_gap = (nc > 4) ? 4 : 8;
    int chk_after = (nc > 4) ? 14 : 22;
    for (int i = 0; i < nc; i++) {
        label_w(scr, chk[i], f_body, C_INK2, M, y, SW - 2 * M);
        y += lh + chk_gap;
    }
    if (nc) y += chk_after;
    /* 选项行高按剩余空间自适应，最多铺到 hint_y - 18，绝不压底部提示/状态栏 */
    int avail = (hint_y - 18) - y;
    int row_step = 66, row_h = 58;
    if (n > 0 && avail < n * row_step) {
        row_step = avail / n;
        row_h = row_step - 6;
        if (row_h < 40) row_h = 40;
    }
    lv_obj_t * first = NULL;
    for (int i = 0; i < n; i++) {
        lv_obj_t * row = lv_obj_create(scr);
        flat(row, lv_color_hex(C_PAPER));
        lv_obj_set_size(row, SW - 2 * M, row_h);
        lv_obj_set_pos(row, M, y);
        lv_obj_add_flag(row, LV_OBJ_FLAG_CLICKABLE);
        lv_obj_add_event_cb(row, on_row_focus, LV_EVENT_FOCUSED, NULL);
        lv_obj_add_event_cb(row, on_row_focus, LV_EVENT_DEFOCUSED, NULL);
        lv_obj_add_event_cb(row, on_row_pick, LV_EVENT_KEY, (void *)(intptr_t)i);
        lv_obj_add_event_cb(row, on_row_pick, LV_EVENT_CLICKED, (void *)(intptr_t)i);
        lv_group_add_obj(grp, row);
        if (!first) first = row;
        label(row, opts[i], f_lab, C_INK, 26, (row_h - 30) / 2);
        y += row_step;
    }
    if (first) lv_group_focus_obj(first);
    sel_hint = label(scr, "↑ ↓ 选择　·　Enter 确认　·　或直接点这一行", f_small, C_MUTE, M, hint_y);
    footer();
}


/* 命令行瀑布流：pacman/npm 的原话直接滚在界面上，别让用户等"一个不动的条"。
   只保留最后 STREAM_N 行，新行从底部顶入；文本不变就不 set，避免闪烁。 */
#define STREAM_N 14
static lv_obj_t * strm[STREAM_N];
static char strm_cache[STREAM_N][176];

/* 读整个小文件（几 KB），返回字节数 */
static int slurp(const char * path, char * buf, int n)
{
    FILE * f = fopen(path, "r");
    if (!f) { buf[0] = 0; return 0; }
    int k = (int)fread(buf, 1, n - 1, f);
    fclose(f);
    if (k < 0) k = 0;
    buf[k] = 0;
    return k;
}

static void apply_stream(void)
{
    if (!strm[0]) return;
    static char buf[8192];
    int k = slurp(UI_STREAM, buf, sizeof buf);
    if (k <= 0) return;

    /* 切成行，取最后 STREAM_N 行 */
    char * lines[64]; int nl = 0;
    char * p = buf;
    while (*p && nl < 64) {
        lines[nl++] = p;
        char * e = strchr(p, '\n');
        if (!e) break;
        *e = 0; p = e + 1;
    }
    int start = nl > STREAM_N ? nl - STREAM_N : 0;
    for (int i = 0; i < STREAM_N; i++) {
        const char * t = (start + i < nl) ? lines[start + i] : "";
        while (*t == ' ' || *t == '\t') t++;
        if (strcmp(t, strm_cache[i]) != 0) {
            snprintf(strm_cache[i], sizeof strm_cache[i], "%s", t);
            lv_label_set_text(strm[i], strm_cache[i]);
        }
        /* 读到哪一行，眼睛就该落在哪一行：最后一行用墨色，往上渐次退成银灰 */
        lv_obj_set_style_text_color(strm[i],
            lv_color_hex(t[0] ? ((start + i == nl - 1) ? C_INK : C_MUTE) : C_RULE), 0);
    }
}

static void page_stream(void)
{
    /* 这里不再画第二条横线：进度轨已经是一根线，紧挨着再来一根，
       看起来像画错了。日志直接从空白里起，靠留白分组。 */
    int y = 442;

    for (int i = 0; i < STREAM_N; i++) {
        strm_cache[i][0] = 0;
        strm[i] = label(scr, "", f_small, C_MUTE, M, y + i * 18);
        lv_obj_set_width(strm[i], SW - 2 * M);
        lv_label_set_long_mode(strm[i], LV_LABEL_LONG_CLIP);
    }
}

static lv_obj_t * pr_pct, * pr_bar, * pr_line;
static int pr_pw;

static void apply_prog(void)
{
    char pct[16] = "", line[256] = "";
    read1(UI_PCT, pct, sizeof pct);
    read1(UI_LINE, line, sizeof line);
    /* pct 以 - 开头 = 无法估进度（比如 archinstall 写盘）：显示 --，不编数字 */
    if (pct[0] == '-') {
        if (pr_pct) lv_label_set_text(pr_pct, "--");
        if (pr_bar) lv_obj_set_width(pr_bar, 0);
        if (pr_line && line[0]) lv_label_set_text(pr_line, line);
        return;
    }
    int v = 0;
    if (pct[0]) v = atoi(pct);
    if (v < 0) v = 0;
    if (v > 100) v = 100;
    if (pr_pct) lv_label_set_text_fmt(pr_pct, "%d%%", v);
    if (pr_bar) lv_obj_set_width(pr_bar, pr_pw * v / 100);
    if (pr_line && line[0]) {
        char clean[200];
        strip_ansi(line, clean, sizeof clean);
        lv_label_set_text(pr_line, clean);
    }
}

static void page_prog(void)
{
    load_page_text();
    sel_hint = NULL;   /* 上一页的底部提示已经随 clean 消失 */
    lv_obj_clean(scr);
    header(pg_step);

    label_w(scr, pg_title[0] ? pg_title : "正在安装", f_h1, C_INK, M, 176, SW - 2 * M);
    if (pg_sub[0]) label_w(scr, pg_sub, f_body, C_INK2, M, 240, SW - 2 * M);

    pr_line = label_w(scr, "", f_body, C_INK2, M, 346, SW - 2 * M);
    pr_pct  = label(scr, "0%", f_small, C_MUTE, 0, 332);
    lv_obj_align(pr_pct, LV_ALIGN_TOP_RIGHT, -M, 332);

    pr_pw = SW - 2 * M;
    lv_obj_t * track = lv_obj_create(scr);
    flat(track, lv_color_hex(C_RULE));
    lv_obj_set_size(track, pr_pw, 2);
    lv_obj_set_pos(track, M, 402);

    pr_bar = lv_obj_create(scr);
    flat(pr_bar, lv_color_hex(C_INK));
    lv_obj_set_size(pr_bar, 0, 2);
    lv_obj_set_pos(pr_bar, M, 402);

    page_stream();
    footer();
    apply_prog();
    apply_stream();
}

/* 密码页：textarea + lvgl 自带键盘。用户不需要碰 tty。 */
static void on_kb_ready(lv_event_t * e)
{
    lv_obj_t * kb = (lv_obj_t *)lv_event_get_target(e);
    lv_obj_t * ta = lv_keyboard_get_textarea(kb);
    const char * t = ta ? lv_textarea_get_text(ta) : "";
    if (t && t[0]) write_text(UI_TEXT, t);
}

static void on_ta_ready(lv_event_t * e)
{
    lv_obj_t * ta = (lv_obj_t *)lv_event_get_target(e);
    const char * t = lv_textarea_get_text(ta);
    if (t && t[0]) write_text(UI_TEXT, t);
}

static lv_obj_t * pw_ta;

static void page_pass(void)
{
    load_page_text();
    sel_hint = NULL;   /* 上一页的底部提示已经随 clean 消失 */
    lv_obj_clean(scr);
    header(pg_step);

    label_w(scr, pg_title[0] ? pg_title : "输入内容", f_h1, C_INK, M, 150, SW - 2 * M);
    if (pg_sub[0]) label_w(scr, pg_sub, f_body, C_INK2, M, 224, SW - 2 * M);

    pw_ta = lv_textarea_create(scr);
    lv_obj_set_size(pw_ta, SW - 2 * M, 56);
    lv_obj_set_pos(pw_ta, M, 262);
    lv_textarea_set_one_line(pw_ta, true);
    lv_textarea_set_password_mode(pw_ta, true);
    lv_textarea_set_placeholder_text(pw_ta, "输入后按 Enter 确认");
    lv_obj_set_style_border_width(pw_ta, 1, 0);
    lv_obj_set_style_border_color(pw_ta, lv_color_hex(C_LINE), 0);
    lv_obj_set_style_radius(pw_ta, 0, 0);
    lv_obj_set_style_bg_color(pw_ta, lv_color_hex(C_CARD), 0);
    lv_obj_set_style_text_font(pw_ta, f_body, 0);
    lv_obj_add_event_cb(pw_ta, on_ta_ready, LV_EVENT_READY, NULL);
    /* 物理键盘的字符和回车都发给焦点对象：不把 textarea 放进 group 并聚焦，
       只有屏幕键盘能输入，密码这种长串没法打。 */
    if (grp) {
        lv_group_add_obj(grp, pw_ta);
        lv_group_focus_obj(pw_ta);
    }

    lv_obj_t * kb = lv_keyboard_create(scr);
    lv_obj_set_size(kb, SW - 2 * M, 300);
    lv_obj_align(kb, LV_ALIGN_BOTTOM_MID, 0, -80);
    lv_keyboard_set_mode(kb, LV_KEYBOARD_MODE_TEXT_LOWER);
    lv_keyboard_set_textarea(kb, pw_ta);
    lv_obj_add_event_cb(kb, on_kb_ready, LV_EVENT_READY, NULL);

    label(scr, "输入完按 Enter，或点屏幕键盘上的对勾。", f_small, C_MUTE, M, 336);
    footer();
}

/* ---------------------------------------------------------------- 准备页 */
/* 准备页的对象句柄（原先挂在已删除的选择页旁边，一并搬回来） */
static lv_obj_t * ins_step, * ins_pct, * ins_bar;
static int ins_pw;

/* CLI 现场拉：这一屏只回答两件事 —— 在做什么、做到哪了。 */
static void apply_cli_status(void)
{
    char l1[32] = "", l2[200] = "";
    FILE * f = fopen(CLI_FILE, "r");
    if (!f) return;
    if (!fgets(l1, sizeof l1, f)) { fclose(f); return; }
    if (!fgets(l2, sizeof l2, f)) l2[0] = 0;
    fclose(f);

    char * p;
    if ((p = strpbrk(l1, "\r\n"))) *p = 0;
    if ((p = strpbrk(l2, "\r\n"))) *p = 0;

    int pct = atoi(l1);
    if (pct < 0) pct = 0;
    if (pct > 100) pct = 100;
    if (ins_pct) lv_label_set_text_fmt(ins_pct, "%d%%", pct);
    if (ins_step && l2[0]) lv_label_set_text(ins_step, l2);
    if (ins_bar) lv_obj_set_width(ins_bar, ins_pw * pct / 100);
}

static void page_install(void)
{
    sel_hint = NULL;   /* 上一页的底部提示已经随 clean 消失 */
    lv_obj_clean(scr);
    load_page_text();
    header(pg_step[0] ? pg_step : "");

    label(scr, pg_title[0] ? pg_title : "准备您的 CLI", f_h1, C_INK, M, 170);
    label_w(scr, pg_sub[0] ? pg_sub : "本机现场下载安装，不预置在安装盘里。",
            f_body, C_INK2, M, 236, SW - 2 * M);

    ins_step = label_w(scr, "开始…", f_body, C_INK2, M, 316, SW - 2 * M - 90);
    ins_pct  = label(scr, "0%", f_small, C_MUTE, 0, 318);
    lv_obj_align(ins_pct, LV_ALIGN_TOP_RIGHT, -M, 318);

    /* 一条极细分割线当进度轨，填充部分用墨黑，不用彩色 */
    ins_pw = SW - 2 * M;
    lv_obj_t * track = lv_obj_create(scr);
    flat(track, lv_color_hex(0xE3E0D9));
    lv_obj_set_size(track, ins_pw, 2);
    lv_obj_set_pos(track, M, 386);

    ins_bar = lv_obj_create(scr);
    flat(ins_bar, lv_color_hex(C_INK));
    lv_obj_set_size(ins_bar, 0, 2);
    lv_obj_set_pos(ins_bar, M, 386);

    label_w(scr, "大小、速度、剩余时间实时更新；下载失败会停下并说明原因，不会跳过去。",
            f_small, C_MUTE, M, 410, SW - 2 * M);

    page_stream();
    footer();
    apply_cli_status();
    apply_stream();
}

/* ---------------------------------------------------------------- 物理键盘字符 */
/* lv_evdev 只把方向/回车/退格/ESC 映射成 LV_KEY_*，字母数字一个都不发。
   用户名和密码必须能从实体键盘打进去，所以另起一个 keypad indev：
   自己读 /dev/input/eventN 的 EV_KEY，按 US 布局转 ASCII 塞进焦点 textarea。
   特殊键仍交给 lv_evdev 那一路，这里只发可打印字符，不会重复。 */
static int ascii_fd[8];
static int ascii_nfd;
static uint32_t ascii_q[64];
static int ascii_qh, ascii_qt;
static int ascii_shift_l, ascii_shift_r, ascii_caps;
static int ascii_up;
static uint32_t ascii_last;

static void ascii_enq(uint32_t c)
{
    int nx = (ascii_qt + 1) % 64;
    if (nx == ascii_qh) return;
    ascii_q[ascii_qt] = c;
    ascii_qt = nx;
}

static uint32_t ascii_of(int code, int sh, int caps)
{
    static const char * d0 = "1234567890", * d1 = "!@#$%^&*()";
    static const char * q0 = "qwertyuiop", * q1 = "QWERTYUIOP";
    static const char * a0 = "asdfghjkl",  * a1 = "ASDFGHJKL";
    static const char * z0 = "zxcvbnm",    * z1 = "ZXCVBNM";
    if (code >= KEY_Q && code <= KEY_P) return (uint32_t)(sh ? q1 : q0)[code - KEY_Q];
    if (code >= KEY_A && code <= KEY_L) return (uint32_t)(sh ? a1 : a0)[code - KEY_A];
    if (code >= KEY_Z && code <= KEY_M) return (uint32_t)(sh ? z1 : z0)[code - KEY_Z];
    if (code >= KEY_1 && code <= KEY_0) return (uint32_t)(sh ? d1 : d0)[code - KEY_1];
    switch (code) {
    case KEY_MINUS:      return sh ? '_' : '-';
    case KEY_EQUAL:      return sh ? '+' : '=';
    case KEY_LEFTBRACE:  return sh ? '{' : '[';
    case KEY_RIGHTBRACE: return sh ? '}' : ']';
    case KEY_SEMICOLON:  return sh ? ':' : ';';
    case KEY_APOSTROPHE: return sh ? '"' : '\'';
    case KEY_GRAVE:      return sh ? '~' : '`';
    case KEY_BACKSLASH:  return sh ? '|' : '\\';
    case KEY_COMMA:      return sh ? '<' : ',';
    case KEY_DOT:        return sh ? '>' : '.';
    case KEY_SLASH:      return sh ? '?' : '/';
    case KEY_SPACE:      return ' ';
    case KEY_KPASTERISK: return '*';
    default: break;
    }
    if (code >= KEY_KP1 && code <= KEY_KP0) return (uint32_t)"1234567890"[code - KEY_KP1];
    if (code == KEY_KPMINUS) return '-';
    if (code == KEY_KPPLUS) return '+';
    if (code == KEY_KPDOT) return '.';
    (void)caps;
    return 0;
}

static void ascii_drain(void)
{
    for (int i = 0; i < ascii_nfd; i++) {
        for (;;) {
            struct input_event ev;
            ssize_t n = read(ascii_fd[i], &ev, sizeof ev);
            if (n < 0 && errno == EINTR) continue;
            if (n != (ssize_t)sizeof ev) break;
            if (ev.type != EV_KEY) continue;
            if (ev.code == KEY_LEFTSHIFT) { ascii_shift_l = ev.value != 0; continue; }
            if (ev.code == KEY_RIGHTSHIFT) { ascii_shift_r = ev.value != 0; continue; }
            if (ev.code == KEY_CAPSLOCK) { if (ev.value == 1) ascii_caps = !ascii_caps; continue; }
            if (ev.value != 1) continue;   /* 抬起和自动重复不产生字符 */
            int sh = (ascii_shift_l || ascii_shift_r);
            int code = ev.code;
            int letter = (code >= KEY_Q && code <= KEY_P) || (code >= KEY_A && code <= KEY_L)
                         || (code >= KEY_Z && code <= KEY_M);
            uint32_t c = ascii_of(code, letter ? (sh ^ ascii_caps) : sh, letter ? (sh ^ ascii_caps) : sh);
            if (c) ascii_enq(c);
        }
    }
}

static void ascii_read_cb(lv_indev_t * indev, lv_indev_data_t * data)
{
    (void)indev;
    ascii_drain();
    if (ascii_up) {
        data->state = LV_INDEV_STATE_RELEASED;
        data->key = ascii_last;
        ascii_up = 0;
        data->continue_reading = (ascii_qh != ascii_qt);
        return;
    }
    if (ascii_qh != ascii_qt) {
        uint32_t c = ascii_q[ascii_qh];
        ascii_qh = (ascii_qh + 1) % 64;
        ascii_last = c;
        ascii_up = 1;
        data->state = LV_INDEV_STATE_PRESSED;
        data->key = c;
        data->continue_reading = 1;   /* 立刻再读一次，把抬起发出去 */
        return;
    }
    data->state = LV_INDEV_STATE_RELEASED;
    data->key = ascii_last;
    data->continue_reading = 0;
}

/* ---------------------------------------------------------------- 路由 */
static char cur_page[16] = "";
static int qr_drawn = -1;   /* -1 未知，0 无码，1 有码 */

/* 页码还没落盘时的第一屏。以前这里落到登录页，开机就闪一下"扫码待加载"，
   用户第一眼看到的是二维码占位，而不是"我在干什么"。 */
static void page_boot(void)
{
    sel_hint = NULL;   /* 上一页的底部提示已经随 clean 消失 */
    lv_obj_clean(scr);
    header("");
    label(scr, "正在启动", f_h1, C_INK, M, 176);
    label(scr, "正在准备安装环境，马上就好。", f_body, C_INK2, M, 240);
    footer();
}

static void route(const char * want);   /* 下面 pend_cb 要用 */

static char pend[16];
static int pend_on;

static void pend_cb(void * a)
{
    (void)a;
    pend_on = 0;
    if (pend[0]) { cur_page[0] = '\0'; route(pend); }
}

/* 重画一律延到 lv_timer_handler 的异步阶段做：在 tick 回调里 lv_obj_clean
   等于在 LVGL 渲染/遍历对象的时候把它们删掉，实测必崩（rc=139，屏幕停住）。
   这就是"扫完码页面卡滞"的直接原因。 */
static void set_pending(const char * p)
{
    if (pend_on) return;
    snprintf(pend, sizeof pend, "%s", p);
    pend_on = 1;
    lv_async_call(pend_cb, NULL);
}

static void route(const char * want)
{
    if (strcmp(cur_page, want) == 0) return;
    strncpy(cur_page, want, sizeof cur_page - 1);
    /* 上一页的行对象已经被 lv_obj_clean 删了，group 里还留着它们的指针：
       焦点落不上去，第一次 Enter 只是"选焦点"，用户得按两次才确认。 */
    page_born_ms = lv_tick_get();
    g_key = 0;
    ascii_qh = ascii_qt = 0;
    ascii_up = 0;
    if (grp) lv_group_remove_all_objs(grp);
    if (strcmp(want, "list") == 0 || strcmp(want, "choice") == 0) { page_list(); }
    else if (strcmp(want, "prog") == 0) { page_prog(); }
    else if (strcmp(want, "pass") == 0) { page_pass(); }
    else if (strcmp(want, "install") == 0) { page_install(); }
    else if (strcmp(want, "login") == 0) { qr_drawn = (access(QR_PNG, R_OK) == 0); page_login(); }
    else { page_boot(); }
}

static void * tty_keys(void * arg)
{
    (void)arg;
    if (!tty_fallback) return NULL;   /* evdev 键盘在，别开这条 */
    int fd = open("/dev/tty9", O_RDONLY | O_NONBLOCK);
    if (fd < 0) return NULL;
    struct termios tio;
    if (tcgetattr(fd, &tio) == 0) {
        tio.c_lflag &= ~(ICANON | ECHO);
        tio.c_cc[VMIN] = 0;
        tio.c_cc[VTIME] = 0;
        tcsetattr(fd, TCSANOW, &tio);
    }
    for (;;) {
        unsigned char b = 0;
        if (read(fd, &b, 1) != 1) { usleep(20000); continue; }
        if (b == 0x1b) {
            unsigned char sq[2] = { 0, 0 };
            if (read(fd, sq, 2) == 2 && sq[0] == '[') {
                if (sq[1] == 'A') g_key = 1;
                else if (sq[1] == 'B') g_key = 2;
            }
        } else if (b == '\r' || b == '\n') {
            g_key = 3;
        } else if (b == 'k') {
            g_key = 1;
        } else if (b == 'j') {
            g_key = 2;
        }
    }
    return NULL;
}

static void tick(lv_timer_t * t)
{
    (void)t;

    /* 指针有没有真的动过：点击确认只认"刚动过鼠标"的手，不认设备补发的假点击 */
    if (ptr_indev) {
        static lv_point_t last = { -1, -1 };
        lv_point_t p;
        lv_indev_get_point(ptr_indev, &p);
        if (p.x != last.x || p.y != last.y) {
            last = p;
            motion_tick = lv_tick_get();
        }
    }

    /* 两条输入通路（evdev、VT 字节流）都往 g_key 里落，这里统一收口并去抖 */
    static uint32_t last_ms, last_key;
    int k = g_key;
    if (k) {
        g_key = 0;
        uint32_t now = lv_tick_get();
        if (now - page_born_ms < 400) { k = 0; }        /* 换页 0.4s 内的键是上一页按的 */
        if (k && !(k == last_key && (now - last_ms) < 200)) {
            last_ms = now;
            last_key = k;
            if (k == 1) lv_group_focus_prev(grp);
            else if (k == 2) lv_group_focus_next(grp);
            else if (k == 3) lv_group_send_data(grp, LV_KEY_ENTER);
        }
    }

    char buf[16] = "";
    FILE * f = fopen(PAGE_FILE, "r");
    if (f) {
        if (fgets(buf, sizeof buf, f)) {
            char * p = strpbrk(buf, "\r\n");
            if (p) *p = 0;
        }
        fclose(f);
    }
    /* 心跳 250ms 翻一次，与页面无关：它证明的是"UI 循环还活着" */
    {
        static uint32_t last_hb;
        uint32_t nowh = lv_tick_get();
        if (nowh - last_hb >= 250) {
            last_hb = nowh;
            hb_beat++;
            if (hb_lab) {
                /* 点会翻、数字会涨：停了就是真卡住 */
                lv_label_set_text_fmt(hb_lab, "%s 心跳 %u",
                                      (hb_beat & 1) ? "●" : "○", hb_beat);
            }
        }
    }

    /* 状态栏每秒刷一次：CPU/内存要的是趋势，120ms 刷一遍等于自己吃 CPU */
    {
        static uint32_t last_sb;
        uint32_t now = lv_tick_get();
        if (now - last_sb >= 1000) {
            last_sb = now;
            update_status();
            /* 活动 VT 上的任何控制台输出都直接写同一块 framebuffer，
               LVGL 只重画脏区，被擦掉的部分就会一直是黑的。整屏重绘一次最省事。 */
            lv_obj_invalidate(lv_screen_active());
        }
    }

    /* 页面切换优先：以前这里先判 install 就 return，结果准备页永远出不去 */
    /* 标题/副标题改了也要重画：只盯 ui-page 的话，向导换了文案屏幕还是老字
       （实测"上面四条"改成"下面四条"，文件变了、屏幕没变）。 */
    static long sub_mt = -1;
    struct stat sst;
    long now_mt = (stat("/run/qorch/ui-sub", &sst) == 0) ? (long)sst.st_mtime : -1;
    if (sub_mt != -1 && now_mt != sub_mt && buf[0]) {
        sub_mt = now_mt; set_pending(buf); return;
    }
    sub_mt = now_mt;
    /* ui_pass 连续问两次（密码/再输一次、Key 输错重来）时 page 文件内容没变。
       向导每次写一个新的 ui-gen，这里看到代号变了就重画 pass 页，清空输入框。 */
    {
        static char seen_gen[32];
        char gen[32] = "";
        read1(UI_GEN, gen, sizeof gen);
        if (strcmp(gen, seen_gen) != 0) {
            strncpy(seen_gen, gen, sizeof seen_gen - 1);
            if (strcmp(cur_page, "pass") == 0 && strcmp(buf, "pass") == 0) {
                cur_page[0] = 0;
                set_pending("pass");
                return;
            }
        }
    }
    if (buf[0] && strcmp(buf, cur_page) != 0) { set_pending(buf); return; }

    /* 准备页 / 进度页：状态与瀑布流都要跟着文件变，用户看得见在动 */
    if (strcmp(cur_page, "prog") == 0 || strcmp(cur_page, "install") == 0) {
        static uint32_t last_st;
        uint32_t now2 = lv_tick_get();
        if (strcmp(cur_page, "prog") == 0) apply_prog(); else apply_cli_status();
        /* 瀑布流 200ms 一刷：快了像流水，慢了像卡死 */
        if (now2 - last_st >= 200) { last_st = now2; apply_stream(); }
        return;
    }

    /* 登录页要能等二维码：CLI 随时可能生成或清理 /tmp/qr.png */
    if (strcmp(cur_page, "login") == 0) {
        /* 两种变化都要重画：二维码出现/换新/被清掉，以及 login.sh 把状态改成 ok。
           只看 png 在不在的话，扫码成功那一下屏幕不会有任何回执。 */
        int have = (access(QR_PNG, R_OK) == 0) ? 1 : 0;
        if (access("/run/qorch/ui-login", F_OK) == 0) {
            char b[16] = "";
            FILE * uf = fopen("/run/qorch/ui-login", "r");
            if (uf) { if (!fgets(b, sizeof b, uf)) b[0] = 0; fclose(uf); }
            if (strncmp(b, "ok", 2) == 0) have = 2;
        }
        if (have != qr_drawn) { qr_drawn = have; set_pending("login"); }
    }
}

int main(void)
{
    lv_init();

    lv_fs_stdio_init();          /* 没有这一句，lv_image 读不到任何文件 */
    lv_display_t * disp = lv_linux_fbdev_create();
    lv_linux_fbdev_set_file(disp, "/dev/fb0");

    SW = lv_display_get_horizontal_resolution(NULL);
    SH = lv_display_get_vertical_resolution(NULL);
    M = (SW >= 1100) ? 96 : 56;

    f_h1    = lv_freetype_font_create(FONT_CN, LV_FREETYPE_FONT_RENDER_MODE_BITMAP, 50, LV_FREETYPE_FONT_STYLE_NORMAL);
    f_h2    = lv_freetype_font_create(FONT_CN, LV_FREETYPE_FONT_RENDER_MODE_BITMAP, 32, LV_FREETYPE_FONT_STYLE_NORMAL);
    f_body  = lv_freetype_font_create(FONT_CN, LV_FREETYPE_FONT_RENDER_MODE_BITMAP, 20, LV_FREETYPE_FONT_STYLE_NORMAL);
    f_small = lv_freetype_font_create(FONT_CN, LV_FREETYPE_FONT_RENDER_MODE_BITMAP, 14, LV_FREETYPE_FONT_STYLE_NORMAL);
    f_lab   = lv_freetype_font_create(FONT_CN, LV_FREETYPE_FONT_RENDER_MODE_BITMAP, 23, LV_FREETYPE_FONT_STYLE_NORMAL);
    f_wm    = lv_freetype_font_create(FONT_CN, LV_FREETYPE_FONT_RENDER_MODE_BITMAP, 17, LV_FREETYPE_FONT_STYLE_NORMAL);
    const char * num_font = (access(FONT_NUM, R_OK) == 0) ? FONT_NUM : FONT_CN;
    f_num   = lv_freetype_font_create(num_font, LV_FREETYPE_FONT_RENDER_MODE_BITMAP, 11, LV_FREETYPE_FONT_STYLE_NORMAL);

    grp = lv_group_create();
    lv_group_set_wrap(grp, true);

    /* 键盘：archiso 没有 udev，直接用 /proc/bus/input/devices 定位 */
    {
        FILE * f = fopen("/proc/bus/input/devices", "r");
        int kev[8]; int nk = 0;
        if (f) {
            char line[512];
            while (fgets(line, sizeof line, f)) {
                if (strstr(line, "Handlers=") && strstr(line, "kbd")) {
                    char * q = strstr(line, "event");
                    int n;
                    if (q && sscanf(q, "event%d", &n) == 1 && nk < 8) kev[nk++] = n;
                }
            }
            fclose(f);
        }
        /* 每一条带 kbd 的 event 都挂上：枚举可能先撞到电源键之类 */
        for (int i = 0; i < nk; i++) {
            char path[64];
            snprintf(path, sizeof path, "/dev/input/event%d", kev[i]);
            lv_indev_t * kb = lv_evdev_create(LV_INDEV_TYPE_KEYPAD, path);
            if (kb) { lv_indev_set_group(kb, grp); tty_fallback = 0; }
            int fd = open(path, O_RDONLY | O_NONBLOCK | O_CLOEXEC);
            if (fd >= 0 && ascii_nfd < 8) ascii_fd[ascii_nfd++] = fd;
            else if (fd >= 0) close(fd);
        }
        if (ascii_nfd > 0) {
            lv_indev_t * ak = lv_indev_create();
            lv_indev_set_type(ak, LV_INDEV_TYPE_KEYPAD);
            lv_indev_set_read_cb(ak, ascii_read_cb);
            lv_indev_set_group(ak, grp);
        }
        /* 鼠标：用户第一反应是拿鼠标点，必须接上，否则看着像死屏 */
        {
            FILE * m = fopen("/proc/bus/input/devices", "r");
            int me = -1;
            if (m) {
                char line[512];
                while (fgets(line, sizeof line, m)) {
                    if (strstr(line, "Handlers=") && strstr(line, "mouse")) {
                        char * q = strstr(line, "event");
                        if (q) { int n; if (sscanf(q, "event%d", &n) == 1) me = n; break; }
                    }
                }
                fclose(m);
            }
            if (me >= 0) {
                char path[64];
                snprintf(path, sizeof path, "/dev/input/event%d", me);
                ptr_indev = lv_evdev_create(LV_INDEV_TYPE_POINTER, path);
            }
        }
    }
    system("echo 0 > /sys/class/graphics/fbcon/cursor_blink 2>/dev/null");

    scr = lv_screen_active();
    flat(scr, lv_color_hex(C_PAPER));
    /* 开机第一屏是中性启动页：以前这里直接画登录页，于是每次开机都先闪一下
       "扫码待加载"。页码落盘后由 tick 自动切走。 */
    page_boot();
    strncpy(cur_page, "boot", sizeof cur_page - 1);

    { pthread_t th; if (pthread_create(&th, NULL, tty_keys, NULL) == 0) pthread_detach(th); }
    lv_timer_create(tick, 120, NULL);

    while (1) {
        uint32_t d = lv_timer_handler();
        if (d == LV_NO_TIMER_READY) d = 20;
        usleep(d * 1000);
    }
    return 0;
}
