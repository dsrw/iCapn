// ST7789 decoder that writes straight into a canvas ImageData's RGBA buffer.
// Mirrors st7789.mjs but for the browser (no PNG/zlib). Fed the (isData, byte)
// stream from the display SPI bus.

const CMD_CASET = 0x2a, CMD_RASET = 0x2b, CMD_RAMWR = 0x2c, CMD_RAMWRC = 0x3c,
      CMD_MADCTL = 0x36, CMD_COLMOD = 0x3a;

export class ST7789Canvas {
  constructor(imageData, w = 240, h = 240) {
    this.w = w; this.h = h;
    this.data = imageData.data;            // Uint8ClampedArray, RGBA
    for (let i = 0; i < w * h; i++) this.data[i * 4 + 3] = 255;
    this.cmd = -1; this.args = [];
    this.xs = 0; this.xe = w - 1; this.ys = 0; this.ye = h - 1;
    this.x = 0; this.y = 0; this.pixHi = -1;
    this.swap = false;
    this.dirty = true;
  }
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
      case CMD_RAMWR: case CMD_RAMWRC: this._pix(b); break;
    }
  }
  _pix(b) {
    if (this.pixHi < 0) { this.pixHi = b; return; }
    let c = ((this.pixHi << 8) | b) & 0xffff; this.pixHi = -1;
    if (this.swap) c = ((c & 0xff) << 8) | (c >> 8);
    const r5 = (c >> 11) & 0x1f, g6 = (c >> 5) & 0x3f, b5 = c & 0x1f;
    if (this.x >= 0 && this.x < this.w && this.y >= 0 && this.y < this.h) {
      const o = (this.y * this.w + this.x) * 4;
      this.data[o] = (r5 * 527 + 23) >> 6;
      this.data[o + 1] = (g6 * 259 + 33) >> 6;
      this.data[o + 2] = (b5 * 527 + 23) >> 6;
      this.data[o + 3] = 255;
      this.dirty = true;
    }
    this.x++;
    if (this.x > this.xe) { this.x = this.xs; this.y++; if (this.y > this.ye) this.y = this.ys; }
  }
}
