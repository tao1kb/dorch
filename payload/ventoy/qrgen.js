#!/usr/bin/env node
// qorch · 把授权 URL 生成二维码 PNG（给 lvgl 的二维码卡片用）
//
//   qrgen.js <url> <out.png> [scale]
//
// 用 qianwen CLI 自带的 qrcode-generator 出矩阵，再用 node 的 zlib 手写 8-bit 灰度 PNG——
// 不新增依赖，也不依赖 live 里有没有 python qrcode / ImageMagick。
// 白底黑块 + 4 模块静区，scale 默认 8px/模块。
'use strict';

const fs = require('fs');
const zlib = require('zlib');

function crc32(buf) {
  let c, crc = 0xffffffff;
  for (let i = 0; i < buf.length; i++) {
    c = (crc ^ buf[i]) & 0xff;
    for (let k = 0; k < 8; k++) c = (c & 1) ? (0xedb88320 ^ (c >>> 1)) : (c >>> 1);
    crc = (crc >>> 8) ^ c;
  }
  return (crc ^ 0xffffffff) >>> 0;
}

function chunk(type, data) {
  const len = Buffer.alloc(4); len.writeUInt32BE(data.length, 0);
  const t = Buffer.from(type, 'ascii');
  const crc = Buffer.alloc(4); crc.writeUInt32BE(crc32(Buffer.concat([t, data])), 0);
  return Buffer.concat([len, t, data, crc]);
}

function writeGrayPng(path, width, height, pixels) {
  const ihdr = Buffer.alloc(13);
  ihdr.writeUInt32BE(width, 0);
  ihdr.writeUInt32BE(height, 4);
  ihdr[8] = 8;   // bit depth
  ihdr[9] = 0;   // color type: grayscale
  // 10..12: compression / filter / interlace = 0
  // 每行前面加一个 filter byte 0
  const raw = Buffer.alloc((width + 1) * height);
  for (let y = 0; y < height; y++) {
    raw[y * (width + 1)] = 0;
    pixels.copy(raw, y * (width + 1) + 1, y * width, (y + 1) * width);
  }
  const png = Buffer.concat([
    Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]),
    chunk('IHDR', ihdr),
    chunk('IDAT', zlib.deflateSync(raw, { level: 9 })),
    chunk('IEND', Buffer.alloc(0)),
  ]);
  fs.writeFileSync(path, png);
}

function main() {
  const url = process.argv[2];
  const out = process.argv[3];
  const scale = parseInt(process.argv[4] || '8', 10);
  if (!url || !out) {
    console.error('usage: qrgen.js <url> <out.png> [scale]');
    process.exit(64);
  }
  // qrcode-generator 从 qianwen 的依赖树里解析；显式指定时用 QRGEN_LIB
  const lib = process.env.QRGEN_LIB || 'qrcode-generator';
  const qrcode = require(lib);
  const qr = qrcode(0, 'M');   // 0 = 自动选版本
  qr.addData(url, 'Byte');
  qr.make();

  const n = qr.getModuleCount();
  const quiet = 4;
  const side = (n + quiet * 2) * scale;
  const px = Buffer.alloc(side * side, 255); // 全白

  for (let row = 0; row < n; row++) {
    for (let col = 0; col < n; col++) {
      if (!qr.isDark(row, col)) continue;
      const x0 = (col + quiet) * scale;
      const y0 = (row + quiet) * scale;
      for (let y = 0; y < scale; y++) {
        px.fill(0, (y0 + y) * side + x0, (y0 + y) * side + x0 + scale);
      }
    }
  }
  writeGrayPng(out, side, side, px);
  console.log(`${out} ${side}x${side} modules=${n} scale=${scale}`);
}

main();
