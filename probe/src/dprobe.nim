## iCap'n display-pin probe — finds the ST7789 DC (and, if needed, RST) GPIO.
##
## RP2040 SPI1 pin-muxing forces SCK=GP14, MOSI=GP15, CS=GP13 (the only free pins
## that mux to those SPI1 functions). DC and RST are plain GPIOs among the leftover
## free pins {6,12,21,22,28}. This probe sweeps DC across those candidates (no RST,
## relying on SWRESET), running a clean-room ST7789 init and cycling the panel
## red->green->blue so the correct DC makes the screen show deliberate colors.
## Backlight GP8 is held on (active-high, confirmed). Loops forever.
##
## Drives outputs (SPI + GPIO) on candidate pins; all are free pins, one DC at a
## time. Recoverable via `picotool reboot -f -u`. Clean-room (public datasheet only).

{.emit: """/*INCLUDESECTION*/
#include "pico/stdlib.h"
#include "hardware/spi.h"
#include "hardware/gpio.h"
#include "st7789.h"
#include <stdio.h>
static void *icap_spi1(void) { return (void *)spi1; }
""".}

proc stdio_init_all() {.importc, cdecl, header: "pico/stdlib.h".}
proc sleep_ms(ms: uint32) {.importc, cdecl, header: "pico/stdlib.h".}
proc printf(fmt: cstring) {.importc, varargs, cdecl, header: "<stdio.h>".}

proc gpio_init(gpio: cuint) {.importc, cdecl, header: "hardware/gpio.h".}
proc gpio_set_dir(gpio: cuint, is_out: bool) {.importc, cdecl, header: "hardware/gpio.h".}
proc gpio_put(gpio: cuint, value: bool) {.importc, cdecl, header: "hardware/gpio.h".}

proc icap_spi1(): pointer {.importc, cdecl.}
proc st7789_setup(spi: pointer, sck, mosi, cs, dc: cuint, rst: cint) {.importc, cdecl, header: "st7789.h".}
proc st7789_init() {.importc, cdecl, header: "st7789.h".}
proc st7789_fill(color: uint16) {.importc, cdecl, header: "st7789.h".}

const
  SCK = 14
  MOSI = 15
  CS = 13
  BL = 8
  DC_CANDS = [6, 12, 21, 22, 28]
  RED   = 0xF800'u16
  GREEN = 0x07E0'u16
  BLUE  = 0x001F'u16
  HOLD_MS = 1100'u32

proc try_dc(dc: int, rst: int) =
  let rtxt = (if rst < 0: "none".cstring else: "GP?".cstring)
  printf(">>> DC=GP%d  (SCK=GP14 MOSI=GP15 CS=GP13 RST=%s) — watch for R/G/B\n",
         cint(dc), rtxt)
  st7789_setup(icap_spi1(), cuint(SCK), cuint(MOSI), cuint(CS), cuint(dc), cint(rst))
  st7789_init()
  st7789_fill(RED);   sleep_ms(HOLD_MS)
  st7789_fill(GREEN); sleep_ms(HOLD_MS)
  st7789_fill(BLUE);  sleep_ms(HOLD_MS)

proc main() =
  stdio_init_all()
  sleep_ms(2500)
  printf("\n=== iCap'n display-pin probe (DC sweep) ===\n")
  printf("SPI1 fixed: SCK=GP14 MOSI=GP15 CS=GP13. Backlight GP8 on.\n")
  printf("Sweeping DC over GP6/12/21/22/28, cycling red/green/blue each.\n")
  printf("Watch for the screen showing deliberate colors; note the DC announced.\n\n")
  # backlight on (active-high, confirmed)
  gpio_init(cuint(BL)); gpio_set_dir(cuint(BL), true); gpio_put(cuint(BL), true)
  var loop = 0
  while true:
    inc loop
    printf("--- pass %d (no RST, SWRESET only) ---\n", cint(loop))
    for dc in DC_CANDS:
      try_dc(dc, -1)
      sleep_ms(400)

main()
