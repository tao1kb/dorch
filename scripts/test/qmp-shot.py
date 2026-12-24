#!/usr/bin/env python3
"""通过 QMP 让 qemu 截屏，并顺手转成 PNG（纯标准库，无外部依赖）。

用法：qmp-shot.py <qmp-unix-socket> <out.ppm>
产物：<out.ppm> 和同名 .png（P6 → PNG，zlib 直接编码）。
"""
import json
import os
import socket
import struct
import sys
import time
import zlib


def qmp(sock_path, cmds):
    s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    s.settimeout(10)
    s.connect(sock_path)
    f = s.makefile("rwb")

    def read_msg():
        line = f.readline()
        if not line:
            raise RuntimeError("QMP 连接断开")
        return json.loads(line)

    def recv():
        # 跳过无关事件，直到拿到 return/error
        while True:
            msg = read_msg()
            if "return" in msg or "error" in msg:
                return msg

    read_msg()  # greeting（没有 return/error，不能交给 recv 循环等）
    out = []
    for c in cmds:
        f.write((json.dumps(c) + "\n").encode())
        f.flush()
        out.append(recv())
    s.close()
    return out


def ppm_to_png(ppm_path, png_path):
    with open(ppm_path, "rb") as fh:
        data = fh.read()
    if not data.startswith(b"P6"):
        raise ValueError("不是 P6 PPM")
    # 解析头：P6\n<w> <h>\n<maxval>\n
    pos = 2
    fields = []
    while len(fields) < 3:
        while data[pos:pos + 1].isspace():
            pos += 1
        if data[pos:pos + 1] == b"#":
            while data[pos:pos + 1] != b"\n":
                pos += 1
            continue
        tok = b""
        while not data[pos:pos + 1].isspace():
            tok += data[pos:pos + 1]
            pos += 1
        fields.append(int(tok))
    pos += 1  # 跳过 maxval 后的单个空白
    w, h, maxv = fields
    raw = data[pos:pos + w * h * 3]
    rows = b"".join(b"\x00" + raw[y * w * 3:(y + 1) * w * 3] for y in range(h))

    def chunk(tag, body):
        return struct.pack(">I", len(body)) + tag + body + struct.pack(
            ">I", zlib.crc32(tag + body) & 0xFFFFFFFF)

    png = (b"\x89PNG\r\n\x1a\n"
           + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0))
           + chunk(b"IDAT", zlib.compress(rows, 6))
           + chunk(b"IEND", b""))
    with open(png_path, "wb") as fh:
        fh.write(png)
    return w, h


def main():
    if len(sys.argv) < 3:
        print("用法: qmp-shot.py <qmp-unix-socket> <out.ppm>", file=sys.stderr)
        return 2
    sock_path, out = sys.argv[1], sys.argv[2]
    caps = qmp(sock_path, [{"execute": "qmp_capabilities"},
                           {"execute": "screendump", "arguments": {"filename": out}}])
    if any("error" in m for m in caps):
        print("screendump 失败:", caps, file=sys.stderr)
        return 1
    for _ in range(50):
        if os.path.exists(out) and os.path.getsize(out) > 1000:
            break
        time.sleep(0.2)
    png = os.path.splitext(out)[0] + ".png"
    try:
        w, h = ppm_to_png(out, png)
        print("%s (%dx%d) → %s (%d bytes)" % (out, w, h, png, os.path.getsize(png)))
    except Exception as e:
        print("转 PNG 失败：%s（PPM 仍在）" % e, file=sys.stderr)
        return 0
    return 0


if __name__ == "__main__":
    sys.exit(main())
