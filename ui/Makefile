# dorch 界面（lvgl 9.3.0 · fbdev）—— 从源码构建
#
# 仓库里跟车的二进制是这一份源码编出来的，但**不承诺字节一致**：
# 不同 gcc 版本编出来体积相同、内容会差一点（2026-12-22 实测见下方"可复现性"）。
# 要审计界面就把源码读一遍，要重建就 `make`，要核对就用 scripts/verify-ui-source.sh。
#
#   make                    # 用系统 lvgl 头（默认 ../lvgl，见 LVGL_DIR）
#   make LVGL_DIR=~/lvgl    # 指向你自己的 lvgl v9.3.0 源码树
#   make OUT=/tmp/dorch-ui  # 换输出路径
#   make clean
#
# 依赖：gcc、freetype2（pkg-config 能查到）、lvgl v9.3.0 源码。
# lvgl 不在本仓库里（199MB 第三方树），按 docs/BUILD-UI.md 取。

CC      ?= gcc
LVGL_DIR ?= ../lvgl
OUT     ?= dorch-ui
CFLAGS  ?= -O2 -w
CFLAGS  += -I. -I$(LVGL_DIR) -DLV_CONF_INCLUDE_SIMPLE
CFLAGS  += $(shell pkg-config --cflags freetype2)
LDLIBS  += -lm -lpthread $(shell pkg-config --libs freetype2)

SRC := main.c $(shell find $(LVGL_DIR)/src -name '*.c' 2>/dev/null)

$(OUT): $(SRC) lv_conf.h
	@test -f $(LVGL_DIR)/lvgl.h || { \
	  echo "找不到 lvgl：$(LVGL_DIR)/lvgl.h"; \
	  echo "按 docs/BUILD-UI.md 取 v9.3.0，或 make LVGL_DIR=<路径>"; exit 1; }
	$(CC) $(CFLAGS) main.c $$(find $(LVGL_DIR)/src -name '*.c') -o $@ $(LDLIBS)
	@printf 'built %s (%s bytes)\n' "$@" "$$(wc -c < $@)"

clean:
	rm -f $(OUT)

.PHONY: clean
