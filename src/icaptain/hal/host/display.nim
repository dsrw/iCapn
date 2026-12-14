## LVGL's display on the host build (`-d:sim_host`): flushes land in the panel
## memory in `state.nim` instead of going out over SPI. The same draw buffer
## and driver setup as the ST7789 driver (`hal/pico/display.nim`), so LVGL
## renders the same way; each pixel is decoded to RGBA as the emulator's ST7789
## decoder does (`sim/nemu/lcd.nim`), so the two engines' frames compare.

import ../../ui/lvgl
import ./state

const DRAW_LINES = 40   ## partial-render buffer rows, as on the device

var
  draw_px: seq[uint16]    # lv_color_t is 16 bits (LV_COLOR_DEPTH 16, swapped)
  draw_buf: LvDispDrawBuf
  disp_drv: LvDispDrv

proc flush_cb(drv: ptr LvDispDrv, area: ptr LvArea, px: pointer) {.cdecl.} =
  template io: untyped = host_io
  let src = cast[ptr UncheckedArray[uint16]](px)
  let x1 = int(area.x1); let y1 = int(area.y1)
  let x2 = int(area.x2); let y2 = int(area.y2)
  let w = x2 - x1 + 1
  for y in y1 .. y2:
    for x in x1 .. x2:
      # LV_COLOR_16_SWAP: the buffer is already in wire order (high byte first)
      let v = src[(y - y1) * w + (x - x1)]
      if x < 0 or x >= io.lcd_w or y < 0 or y >= io.lcd_h: continue
      let c = int(((v and 0xff) shl 8) or (v shr 8))
      let p = y * io.lcd_w + x
      io.fb_wire[p * 2] = uint8(c shr 8)
      io.fb_wire[p * 2 + 1] = uint8(c and 0xff)
      let r5 = (c shr 11) and 0x1f
      let g6 = (c shr 5) and 0x3f
      let b5 = c and 0x1f
      io.fb[p * 4] = uint8((r5 * 527 + 23) shr 6)
      io.fb[p * 4 + 1] = uint8((g6 * 259 + 33) shr 6)
      io.fb[p * 4 + 2] = uint8((b5 * 527 + 23) shr 6)
      io.fb[p * 4 + 3] = 255
  io.areas.add [area.x1, area.y1, area.x2, area.y2]
  io.fb_dirty = true
  io.last_flush_us = io.now_us
  lv_disp_flush_ready(drv)

proc display_init*() =
  # The panel's bring-up clears it to black (panel_init on the device): one
  # whole-screen area, so a decoder fed the flushes sees it as it sees the SPI.
  host_io.areas.add [0'i16, 0, int16(host_io.lcd_w - 1), int16(host_io.lcd_h - 1)]
  host_io.last_flush_us = host_io.now_us
  lv_init()
  draw_px = new_seq[uint16](host_io.lcd_w * DRAW_LINES)
  lv_disp_draw_buf_init(addr draw_buf, addr draw_px[0], nil, uint32(draw_px.len))
  lv_disp_drv_init(addr disp_drv)
  disp_drv.hor_res = int16(host_io.lcd_w)
  disp_drv.ver_res = int16(host_io.lcd_h)
  disp_drv.flush_cb = cast[pointer](flush_cb)
  disp_drv.draw_buf = addr draw_buf
  lv_disp_drv_register(addr disp_drv)
