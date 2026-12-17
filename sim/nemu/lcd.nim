# The ST7789 display decoder (st7789.mjs, web/st7789-canvas.mjs), on the SPI
# bytes the firmware sends with the DC pin: an RGBA frame buffer. The page's
# display decodes here, inside the emulator, so no byte crosses to JS.

const
  LCD_W* = 240
  LCD_H* = 240

type
  Lcd* = object
    fb*: array[LCD_W * LCD_H * 4, uint8] # RGBA
    cmd: int
    args: array[4, uint8]
    nargs: int
    xs, xe, ys, ye, x, y: int
    pix_hi: int
    pixels_written*: int
    dirty*: bool                         # a pixel changed since the host last looked

proc init_lcd*(l: var Lcd) =
  for i in 0 ..< LCD_W * LCD_H:
    l.fb[i * 4] = 0
    l.fb[i * 4 + 1] = 0
    l.fb[i * 4 + 2] = 0
    l.fb[i * 4 + 3] = 255
  l.cmd = -1
  l.nargs = 0
  l.xs = 0
  l.ys = 0
  l.xe = LCD_W - 1
  l.ye = LCD_H - 1
  l.x = 0
  l.y = 0
  l.pix_hi = -1
  l.pixels_written = 0
  l.dirty = true

proc pix(l: var Lcd, b: int) {.inline.} =
  if l.pix_hi < 0:
    l.pix_hi = b
    return
  let c = ((l.pix_hi shl 8) or b) and 0xffff
  l.pix_hi = -1
  if l.x >= 0 and l.x < LCD_W and l.y >= 0 and l.y < LCD_H:
    let r5 = (c shr 11) and 0x1f
    let g6 = (c shr 5) and 0x3f
    let b5 = c and 0x1f
    let o = (l.y * LCD_W + l.x) * 4
    l.fb[o] = uint8((r5 * 527 + 23) shr 6)
    l.fb[o + 1] = uint8((g6 * 259 + 33) shr 6)
    l.fb[o + 2] = uint8((b5 * 527 + 23) shr 6)
    l.fb[o + 3] = 255
    inc l.pixels_written
    l.dirty = true
  inc l.x
  if l.x > l.xe:
    l.x = l.xs
    inc l.y
    if l.y > l.ye: l.y = l.ys

proc push*(l: var Lcd, is_data: bool, b: int) =
  if not is_data:
    l.cmd = b
    l.nargs = 0
    if b == 0x2c or b == 0x3c:
      l.x = l.xs
      l.y = l.ys
      l.pix_hi = -1
    return
  case l.cmd
  of 0x2a:
    if l.nargs < 4:
      l.args[l.nargs] = uint8(b)
      inc l.nargs
      if l.nargs == 4:
        l.xs = (int(l.args[0]) shl 8) or int(l.args[1])
        l.xe = (int(l.args[2]) shl 8) or int(l.args[3])
  of 0x2b:
    if l.nargs < 4:
      l.args[l.nargs] = uint8(b)
      inc l.nargs
      if l.nargs == 4:
        l.ys = (int(l.args[0]) shl 8) or int(l.args[1])
        l.ye = (int(l.args[2]) shl 8) or int(l.args[3])
  of 0x2c, 0x3c: l.pix(b)
  else: discard
