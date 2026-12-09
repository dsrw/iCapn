## iCap'n single-pin steady blinker — backlight confirmation.
## Drives ONE GPIO (set via -d:BLPIN=N) clean on/off at a fixed 1s/1s rate forever.
## If the LCD backlight blinks in lockstep, that pin is the backlight enable.
## Recoverable via `picotool reboot -f -u` (verified). Clean-room.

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

const BLPIN {.intdefine.} = 8

proc main() =
  stdio_init_all()
  sleep_ms(2000)
  printf("\n=== iCap'n steady blink on GP%d (1s on / 1s off) ===\n", cint(BLPIN))
  gpio_init(cuint(BLPIN))
  gpio_set_dir(cuint(BLPIN), true)
  var on = false
  while true:
    on = not on
    gpio_put(cuint(BLPIN), on)
    printf("GP%d = %s\n", cint(BLPIN), (if on: "HIGH".cstring else: "LOW".cstring))
    sleep_ms(1000)

main()
