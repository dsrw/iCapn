## iCap'n backlight-pin probe — finds the ST7789 backlight-enable GPIO.
##
## The LED probe showed the LCD flickering while one candidate was driven (as
## WS2812 data), so that pin controls the backlight. This probe drives each
## candidate as a CLEAN push-pull GPIO, blinking it a number of times equal to its
## position (same candidate order as lprobe), so the backlight blinks a countable
## number of times — no WS2812 flicker. Watch the LCD; count the clean blinks.
##
## Only one candidate driven at a time; each returned to input afterward. No
## crash/hang paths; recoverable via `picotool reboot -f -u` (verified). Clean-room.

{.emit: """/*INCLUDESECTION*/
#include "pico/stdlib.h"
#include <stdio.h>
""".}

proc stdio_init_all() {.importc, cdecl, header: "pico/stdlib.h".}
proc sleep_ms(ms: uint32) {.importc, cdecl, header: "pico/stdlib.h".}
proc printf(fmt: cstring) {.importc, varargs, cdecl, header: "<stdio.h>".}

proc gpio_init(gpio: cuint) {.importc, cdecl, header: "hardware/gpio.h".}
proc gpio_set_dir(gpio: cuint, is_out: bool) {.importc, cdecl, header: "hardware/gpio.h".}
proc gpio_put(gpio: cuint, value: bool) {.importc, cdecl, header: "hardware/gpio.h".}

const
  ## Same order/positions as lprobe so blink-count = position maps identically.
  CANDIDATES = [22, 21, 7, 12, 13, 14, 15, 28, 6, 8]
  ON_MS  = 400'u32
  OFF_MS = 500'u32
  GAP_MS = 3000'u32          ## dark gap between candidates (groups the blinks)

proc drive_one(idx: int, c: int) =
  printf(">>> GP%d : blink %d time(s)\n", cint(c), cint(idx))
  gpio_init(cuint(c))
  gpio_set_dir(cuint(c), true)
  for b in 0 ..< idx:
    gpio_put(cuint(c), true)
    sleep_ms(ON_MS)
    gpio_put(cuint(c), false)
    sleep_ms(OFF_MS)
  gpio_set_dir(cuint(c), false)   # release to input (safe idle)
  sleep_ms(GAP_MS)

proc main() =
  stdio_init_all()
  sleep_ms(2500)
  printf("\n=== iCap'n backlight-pin probe (clean GPIO blink = position) ===\n")
  printf("Each candidate toggles a clean GPIO its position-count of times.\n")
  printf("Watch the LCD backlight; count the clean blinks on the one that reacts.\n")
  printf("Loops forever.\n\n")
  var pass = 0
  while true:
    inc pass
    printf("--- pass %d ---\n", cint(pass))
    var idx = 0
    for c in CANDIDATES:
      inc idx
      drive_one(idx, c)

main()
