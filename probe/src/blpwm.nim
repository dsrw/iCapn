## iCap'n backlight PWM-dim demo — "breathes" the LCD backlight on GP8 by software
## PWM (1 kHz, duty ramped 0->100->0) to confirm smooth, flicker-free dimming.
## The shipping firmware will use the RP2040 hardware PWM block; this just proves
## the pin dims. Recoverable via `picotool reboot -f -u`. Clean-room.

{.emit: """/*INCLUDESECTION*/
#include "pico/stdlib.h"
#include <stdio.h>
""".}

proc stdio_init_all() {.importc, cdecl, header: "pico/stdlib.h".}
proc sleep_us(us: uint64) {.importc, cdecl, header: "pico/stdlib.h".}
proc printf(fmt: cstring) {.importc, varargs, cdecl, header: "<stdio.h>".}

proc gpio_init(gpio: cuint) {.importc, cdecl, header: "hardware/gpio.h".}
proc gpio_set_dir(gpio: cuint, is_out: bool) {.importc, cdecl, header: "hardware/gpio.h".}
proc gpio_put(gpio: cuint, value: bool) {.importc, cdecl, header: "hardware/gpio.h".}

const
  BLPIN = 8
  PERIOD_US = 1000           ## 1 kHz PWM carrier (flicker-free to the eye)
  STEP_MS = 120              ## dwell per brightness step

proc level(duty_pct: int) =
  ## Drive ~STEP_MS of 1 kHz PWM at the given duty on GP8.
  let on_us = (PERIOD_US * duty_pct) div 100
  let off_us = PERIOD_US - on_us
  let cycles = (STEP_MS * 1000) div PERIOD_US
  for i in 0 ..< cycles:
    if on_us > 0:
      gpio_put(cuint(BLPIN), true)
      sleep_us(uint64(on_us))
    if off_us > 0:
      gpio_put(cuint(BLPIN), false)
      sleep_us(uint64(off_us))

proc main() =
  stdio_init_all()
  sleep_us(2_500_000'u64)
  printf("\n=== iCap'n backlight PWM one-way fade (GP8, 1kHz) ===\n")
  printf("Slow ramp duty 0->100 (~6s), then SNAP back to 0. Watch the LCD:\n")
  printf("is the slow fade dark->bright or bright->dark?\n\n")
  gpio_init(cuint(BLPIN))
  gpio_set_dir(cuint(BLPIN), true)
  while true:
    printf("--- slow fade: duty 0 -> 100 ---\n")
    var d = 0
    while d <= 100:
      level(d)
      d += 2
    printf("--- SNAP back to 0 ---\n")   # instant jump = the reset marker

main()
