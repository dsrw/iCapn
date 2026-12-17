## ST7789 panel driver + LVGL display registration (SPEC §14).
##
## STD10 panel (confirmed by probe, clean-room from the public ST7789
## datasheet): 240x240, hardware SPI1, no RST pin (SWRESET only), SPI mode 3,
## COLMOD RGB565, INVON. LV_COLOR_16_SWAP=1 means the LVGL buffer bytes are
## already in the panel's wire order, so the flush streams them straight out.
##
## `panel_init` is called by the HAL at boot with the board's pins;
## `display_init` (LVGL + the driver) by whichever core renders.

import ./sdk
import ../../ui/lvgl

const
  LCD_W = 240
  LCD_H = 240
  DRAW_LINES = 40   ## partial-render buffer: 240 x 40 px x 2 B ~= 19 KiB

var
  draw_px: array[LCD_W * DRAW_LINES, uint16]  # lv_color_t is 16 bits here
  draw_buf: LvDispDrawBuf
  disp_drv: LvDispDrv
  panel_ready = false   # flush no-ops until panel_init (headless boards)
  cs_pin, dc_pin: cuint

proc write(dc: bool, data: pointer, n: int) =
  ## One SPI transaction: DC low = command, high = data. CS is active-low.
  gpio_put(dc_pin, dc)
  gpio_put(cs_pin, false)
  spi_write_blocking(spi1, cast[ptr uint8](data), csize_t(n))
  gpio_put(cs_pin, true)

proc cmd(c: uint8) =
  var b = c
  write(false, addr b, 1)

proc data(d: open_array[uint8]) = write(true, unsafe_addr d[0], d.len)

proc set_window(x0, y0, x1, y1: int) =
  ## Column/row window, then RAMWR: the panel is ready for a pixel stream.
  cmd(0x2A); data([uint8(x0 shr 8), uint8(x0), uint8(x1 shr 8), uint8(x1)])  # CASET
  cmd(0x2B); data([uint8(y0 shr 8), uint8(y0), uint8(y1 shr 8), uint8(y1)])  # RASET
  cmd(0x2C)                                                                 # RAMWR

proc panel_init*(sck, mosi, cs, dc: cuint) =
  cs_pin = cs; dc_pin = dc
  discard spi_init(spi1, 62_500_000)          # 62.5 MHz (clk_peri/2, RP2040 max)
  spi_set_format(spi1, 8, SPI_CPOL_1, SPI_CPHA_1, SPI_MSB_FIRST)  # mode 3
  gpio_set_function(sck, GPIO_FUNC_SPI)
  gpio_set_function(mosi, GPIO_FUNC_SPI)
  for p in [cs, dc]:
    gpio_init(p); gpio_set_dir(p, true); gpio_put(p, true)

  cmd(0x01); sleep_ms(150)     # SWRESET (no hardware RST pin on the STD10)
  cmd(0x11); sleep_ms(120)     # SLPOUT
  cmd(0x3A); data([0x55'u8])   # COLMOD = 16bpp RGB565
  cmd(0x36); data([0x00'u8])   # MADCTL
  cmd(0x21)                    # INVON
  cmd(0x13)                    # NORON

  # Clear VRAM to black BEFORE turning the display on, so the panel never shows
  # power-on RAM garbage (the "boot static"). DISPON comes after.
  set_window(0, 0, LCD_W - 1, LCD_H - 1)
  var row: array[LCD_W * 2, uint8]
  for y in 0 ..< LCD_H: write(true, addr row[0], row.len)

  cmd(0x29); sleep_ms(50)      # DISPON
  panel_ready = true

proc flush_cb(drv: ptr LvDispDrv, area: ptr LvArea, px: pointer) {.cdecl.} =
  if panel_ready:
    set_window(area.x1, area.y1, area.x2, area.y2)
    let n = (int(area.x2) - int(area.x1) + 1) * (int(area.y2) - int(area.y1) + 1)
    write(true, px, n * 2)
  lv_disp_flush_ready(drv)

proc display_init*() =
  lv_init()
  lv_disp_draw_buf_init(addr draw_buf, addr draw_px[0], nil, uint32(draw_px.len))
  lv_disp_drv_init(addr disp_drv)
  disp_drv.hor_res = LCD_W
  disp_drv.ver_res = LCD_H
  disp_drv.flush_cb = cast[pointer](flush_cb)
  disp_drv.draw_buf = addr draw_buf
  lv_disp_drv_register(addr disp_drv)
