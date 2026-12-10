// ST7789 command/RAMWR decoder: consume the (isData, byte) stream from the
// display SPI bus and maintain a 240x240 RGBA framebuffer. Shared by the
// headless render harness and the browser sim.
//
// The firmware drives a 240x240 panel, COLMOD=RGB565, pixels big-endian
// (high byte first). CASET/RASET set the active window; RAMWR streams pixels
// with column-then-row auto-increment inside that window.

import zlib from 'zlib';

const CMD_CASET = 0x2a, CMD_RASET = 0x2b, CMD_RAMWR = 0x2c, CMD_RAMWRC = 0x3c,
      CMD_MADCTL = 0x36, CMD_COLMOD = 0x3a;

export class ST7789 {
  constructor(w = 240, h = 240) {
    this.w = w; this.h = h;
    this.fb = new Uint8Array(w * h * 4);
    for (let i = 0; i < w * h; i++) this.fb[i * 4 + 3] = 255; // opaque black
    this.cmd = -1; this.args = [];
    this.xs = 0; this.xe = w - 1; this.ys = 0; this.ye = h - 1;
    this.x = 0; this.y = 0;
    this.madctl = 0; this.colmod = 0x55;
    this.pixHi = -1;
    this.swap = false;       // byte-swap RGB565 if colors come out wrong
    this.pixelsWritten = 0;
  }

  // Feed one SPI byte. isData = DC pin high.
  push(isData, b) {
    if (!isData) {
      this.cmd = b; this.args.length = 0;
      if (b === CMD_RAMWR || b === CMD_RAMWRC) { this.x = this.xs; this.y = this.ys; this.pixHi = -1; }
      return;
    }
    switch (this.cmd) {
      case CMD_CASET:
        this.args.push(b);
        if (this.args.length === 4) { this.xs = (this.args[0] << 8) | this.args[1]; this.xe = (this.args[2] << 8) | this.args[3]; }
        break;
      case CMD_RASET:
        this.args.push(b);
        if (this.args.length === 4) { this.ys = (this.args[0] << 8) | this.args[1]; this.ye = (this.args[2] << 8) | this.args[3]; }
        break;
      case CMD_MADCTL: this.madctl = b; break;
      case CMD_COLMOD: this.colmod = b; break;
      case CMD_RAMWR:
      case CMD_RAMWRC: this._pix(b); break;
    }
  }

  _pix(b) {
    if (this.pixHi < 0) { this.pixHi = b; return; }
    let c = ((this.pixHi << 8) | b) & 0xffff; this.pixHi = -1;
    if (this.swap) c = ((c & 0xff) << 8) | (c >> 8);
    const r5 = (c >> 11) & 0x1f, g6 = (c >> 5) & 0x3f, b5 = c & 0x1f;
    const r = (r5 * 527 + 23) >> 6, g = (g6 * 259 + 33) >> 6, bl = (b5 * 527 + 23) >> 6;
    if (this.x >= 0 && this.x < this.w && this.y >= 0 && this.y < this.h) {
      const o = (this.y * this.w + this.x) * 4;
      this.fb[o] = r; this.fb[o + 1] = g; this.fb[o + 2] = bl; this.fb[o + 3] = 255;
      this.pixelsWritten++;
    }
    this.x++;
    if (this.x > this.xe) { this.x = this.xs; this.y++; if (this.y > this.ye) this.y = this.ys; }
  }

  // Minimal PNG encoder (zlib-compressed, filter 0 per scanline).
  toPNG() {
    const { w, h, fb } = this;
    const raw = Buffer.alloc((w * 4 + 1) * h);
    for (let y = 0; y < h; y++) {
      raw[y * (w * 4 + 1)] = 0; // filter: none
      fb.subarray(y * w * 4, (y + 1) * w * 4).forEach((v, i) => { raw[y * (w * 4 + 1) + 1 + i] = v; });
    }
    const idat = zlib.deflateSync(raw, { level: 9 });
    const chunk = (type, data) => {
      const len = Buffer.alloc(4); len.writeUInt32BE(data.length, 0);
      const td = Buffer.concat([Buffer.from(type), data]);
      const crc = Buffer.alloc(4); crc.writeUInt32BE(crc32(td) >>> 0, 0);
      return Buffer.concat([len, td, crc]);
    };
    const ihdr = Buffer.alloc(13);
    ihdr.writeUInt32BE(w, 0); ihdr.writeUInt32BE(h, 4);
    ihdr[8] = 8; ihdr[9] = 6; // 8-bit, RGBA
    return Buffer.concat([
      Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]),
      chunk('IHDR', ihdr), chunk('IDAT', idat), chunk('IEND', Buffer.alloc(0)),
    ]);
  }
}

let crcTable = null;
function crc32(buf) {
  if (!crcTable) {
    crcTable = new Uint32Array(256);
    for (let n = 0; n < 256; n++) { let c = n; for (let k = 0; k < 8; k++) c = c & 1 ? 0xedb88320 ^ (c >>> 1) : c >>> 1; crcTable[n] = c; }
  }
  let c = 0xffffffff;
  for (let i = 0; i < buf.length; i++) c = crcTable[(c ^ buf[i]) & 0xff] ^ (c >>> 8);
  return c ^ 0xffffffff;
}
